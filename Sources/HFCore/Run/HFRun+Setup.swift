import Foundation

extension HFRun {
    /// What this Mac has of the CLI: where `hf` is, the version it answers, and the hub library its Python imports.
    /// Nil fields are what is missing or broken.
    struct Readiness {
        var path: String?
        var version: HFVersion?
        var library: String?

        /// Whether nothing needs installing: an `hf` that answers a version new enough, and a library that imports.
        var ready: Bool { path != nil && library != nil && (version.map { $0 >= HFVersion.largeUpload } ?? false) }
    }

    func readiness() async -> Readiness {
        guard let path = hub.cli else { return Readiness() }
        let version = try? await hub.version()
        let library = version == nil ? nil : try? await hub.library()
        return Readiness(path: path, version: version, library: library)
    }

    /// The CLI installed or updated with pip, then read back: the `hf` on the PATH, its version, its library. A CLI
    /// that is there, new enough and whole is left as it is.
    func setup(progress: @Sendable (String) -> Void) async throws -> HFOutcome {
        var outcome = HFOutcome(action: .setup)
        outcome.expected = [HFExpected(kind: .cli, name: "hf")]
        let before = await readiness()
        if before.ready, let path = before.path, let version = before.version {
            outcome.version = version.description
            outcome.made = [HFMade(kind: .cli, name: "hf", state: .unchanged, path: path)]
            outcome.notes = ["`hf` \(version) is at \(path), and its library imports: nothing was installed. Call `login` if nobody is signed in."]
            return outcome
        }
        progress("Installing the Hugging Face CLI (pip install -U huggingface_hub)")
        let said = try await hub.install()
        let after = await readiness()
        guard let path = after.path else {
            if let folder = HubParse.offPath(said) {
                throw HFError.device("pip installed the `hf` CLI into \(folder), which is not on this Mac's PATH, so no call can find it. The person adds that folder to the PATH the host starts agents with (`export PATH=\"\(folder):$PATH\"` in the shell's profile), then call `setup` again to read it back.")
            }
            throw HFError.device("pip said it installed huggingface_hub, and still no `hf` is on this Mac's PATH. The person installs the CLI in a terminal (`brew install huggingface-cli`, or `pipx install huggingface_hub`), then call `setup` again to read it back.")
        }
        guard let version = after.version else {
            throw HFError.device("`hf` at \(path) did not answer its version after the install. The person runs `hf version` in a terminal to see why, then call `setup` again.")
        }
        guard version >= HFVersion.largeUpload else {
            throw HFError.device("After the install, the `hf` on the PATH (\(path)) is still \(version), older than \(HFVersion.largeUpload): pip updated another Python's copy. The person removes or updates the one at \(path), then call `setup` again.")
        }
        guard after.library != nil else {
            throw HFError.device("`hf` \(version) at \(path) answers, and its Python still cannot import `huggingface_hub`. The person reinstalls the CLI in a terminal (`pipx install --force huggingface_hub`), then call `setup` again.")
        }
        outcome.version = version.description
        outcome.made = [HFMade(kind: .cli, name: "hf", state: before.path == nil ? .written : .rewritten, path: path)]
        outcome.paths = [path]
        let was = before.version.map { " (it was \($0))" } ?? ""
        outcome.notes = ["`hf` \(version) is at \(path)\(was), read back by its version, and its library imports. Call `login` if nobody is signed in."]
        return outcome
    }

    /// The CLI signed in. With a token the host holds: the library's own login, the token on standard input, then read
    /// back by `hf auth whoami`. With none: who is signed in, or, when nobody is, an answer that asks the person for one.
    func login(_ request: HFRequest, progress: @Sendable (String) -> Void) async throws -> HFOutcome {
        var outcome = HFOutcome(action: .login)
        let secret = HFSecret.token
        guard let token = request.token else {
            do {
                let account = try await hub.whoami()
                outcome.user = account.user
                outcome.orgs = account.orgs
                outcome.notes = ["\(account.user) is signed in already, read back by `hf auth whoami`: nothing was changed. To sign in as someone else, the person enters a token into the host as `\(secret.name)`, then call `login` again."]
                return outcome
            } catch let error as HFError where error == .notSignedIn {
                outcome.asked = secret
                outcome.notes = ["Nobody is signed in to Hugging Face on this Mac, and the host holds no `\(secret.name)`. The answer asks the person to enter one, made at \(secret.url) with the write scope; call `login` again once they have. Never ask for the token in the conversation."]
                return outcome
            }
        }
        let before = try? await hub.whoami()
        progress("Signing the Hugging Face CLI in")
        switch try await hub.login(token) {
        case .refused(let why):
            outcome.asked = secret
            outcome.notes = ["The hub refused the `\(secret.name)` the host holds (\(why)). The answer asks the person for a new one, made at \(secret.url) with the write scope; call `login` again once they have entered it."]
            outcome.problems = [HFProblem(kind: "token", text: "The `\(secret.name)` the host holds was refused, so nothing was signed in.")]
            return outcome
        case .signedIn(let user, let access):
            let account: HFAccount
            do {
                account = try await hub.whoami()
            } catch let error as HFError where error == .notSignedIn {
                throw HFError.reach("The hub took the token for \(user), and `hf auth whoami` still says nobody is signed in: the CLI did not keep the login. The person runs `hf auth whoami` in a terminal to see why, then call `login` again.")
            }
            outcome.user = account.user
            outcome.orgs = account.orgs
            outcome.access = access
            let switched = before.map { $0.user != user ? " (\($0.user) was signed in before)" : "" } ?? ""
            outcome.notes = ["Signed in to Hugging Face as \(user)\(switched), read back by `hf auth whoami`\(account.orgs.isEmpty ? "" : ", which may also publish to \(account.orgs.joined(separator: ", "))"). The CLI keeps the login."]
            if account.user != user {
                outcome.problems.append(HFProblem(kind: "environment", text: "`hf auth whoami` answers \(account.user), not \(user): an `HF_TOKEN` set in the environment this agent was started in signs the CLI in ahead of the login just kept. Every call runs as \(account.user) until the person unsets it."))
            }
            if access == "read" {
                outcome.problems.append(HFProblem(kind: "access", text: "The token has the read scope only: `create`, `upload`, `card`, `mirror`, `visibility`, `rename` and `delete` will be refused. The person makes a token with the write scope at \(secret.url), enters it as `\(secret.name)`, then call `login` again."))
            } else if access == "fineGrained" {
                outcome.notes.append("The token is fine-grained: it writes only to the repositories and organizations its own settings name.")
            }
            return outcome
        }
    }
}
