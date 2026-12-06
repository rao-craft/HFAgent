import Foundation

/// What the `hf` CLI and the snippet print, read: who is signed in, a version, a commit's address, and a failure as
/// the kind of refusal it is.
public enum HubParse {
    /// A text without terminal colours and without the CLI's own hint about its traceback.
    public static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{1B}\\[[0-9;]*m", with: "", options: .regularExpression)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.contains("Set HF_DEBUG=1 as environment variable") }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Who `hf auth whoami` says is signed in. The CLI answers in one of four shapes, by its version and by who it
    /// thinks is reading: a JSON object, `user=… orgs=…`, `user: …` lines, or the name on a line of its own.
    public static func account(_ output: HFOutput) throws -> HFAccount {
        let said = plain(output.out)
        let all = said + "\n" + plain(output.err)
        if all.localizedCaseInsensitiveContains("not logged in") { throw HFError.notSignedIn }
        guard output.status == 0 else { throw refusal(output, doing: "hf auth whoami") }
        func orgs(_ text: String?) -> [String] { (text ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        if said.hasPrefix("{"), let object = try? JSONSerialization.jsonObject(with: Data(said.utf8)) as? [String: Any], let user = object["user"] as? String {
            return HFAccount(user: user, orgs: orgs(object["orgs"] as? String))
        }
        var fields: [String: String] = [:]
        let lines = said.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if lines.count == 1, lines[0].hasPrefix("user=") {
            for word in lines[0].split(separator: " ") {
                let pair = word.split(separator: "=", maxSplits: 1).map(String.init)
                if pair.count == 2 { fields[pair[0]] = pair[1] }
            }
        } else {
            for line in lines {
                let pair = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                if pair.count == 2, ["user", "orgs"].contains(pair[0]) { fields[pair[0]] = pair[1] }
            }
            // Before `hf auth whoami`, the name stood alone on the first line.
            if fields["user"] == nil, let first = lines.first, RepoID.isName(first) { fields["user"] = first }
        }
        guard let user = fields["user"], RepoID.isName(user) else {
            throw HFError.reach("`hf auth whoami` answered something that names nobody (\(clipped(said))). Run it in a terminal; if nobody is signed in, call `login`.")
        }
        return HFAccount(user: user, orgs: orgs(fields["orgs"]))
    }

    /// The commit a write's address names: `https://huggingface.co/owner/name/commit/<40 hex>`.
    public static func commit(in text: String) -> String? {
        guard let range = plain(text).range(of: #"/commit/[0-9a-f]{40}"#, options: .regularExpression) else { return nil }
        return String(plain(text)[range].dropFirst(8))
    }

    public static func isCommit(_ text: String) -> Bool { text.range(of: #"^[0-9a-f]{40}$"#, options: .regularExpression) != nil }

    /// Whether the hub refused a write because the owner's private storage is full.
    public static func isStorageLimit(_ text: String) -> Bool { text.localizedCaseInsensitiveContains("storage limit") }

    /// A command that failed, as the refusal it is. `reach` when the hub or the login stood in the way, `device` when
    /// the client is too old to know the command, `call` with the CLI's own words for everything else.
    public static func refusal(_ output: HFOutput, doing: String) -> HFError {
        refusal(said: plain(output.err) + "\n" + plain(output.out), doing: doing)
    }

    public static func refusal(said text: String, status: Int? = nil, type: String? = nil, doing: String) -> HFError {
        let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = said.lowercased()
        func has(_ words: String...) -> Bool { words.contains { lower.contains($0) } }
        if status == 401 || type == "LocalTokenNotFoundError" || has("not logged in", "invalid user token", "invalid username or password", "token is required", "401 client error", "unauthorized for url") {
            return .notSignedIn
        }
        if has("no such command") {
            return .device("This Mac's `hf` does not know `\(doing)` (\(clipped(said, to: 160))). Call `setup` to update it (`pip install -U huggingface_hub`, or the person runs that in a terminal), then call again.")
        }
        if type == "ModuleNotFoundError" || type == "ImportError" || has("no module named") {
            return .noLibrary("python3", said: clipped(said, to: 160))
        }
        if let status, status == 429 || status >= 500 { return .reach("The hub answered \(status) to `\(doing)`: it is busy or down. Call again in a minute.") }
        if has("429 client error", "server error", "connecterror", "connectionerror", "connection error", "max retries", "name resolution", "nodename nor servname",
               "timed out", "readtimeout", "connecttimeout", "network is unreachable", "connection refused", "connection reset", "sslerror") {
            return .reach("The hub is out of reach from this Mac (`\(doing)`: \(clipped(said, to: 200))). Call again when it is online.")
        }
        return .call("`\(doing)` was refused: \(clipped(said)). Correct the call as it says, then call again.")
    }

    /// Why pip did not install the CLI, as the refusal it is: `reach` when the package index was out of reach, `device`
    /// for everything this Mac must change (a Python a package manager owns, no pip, anything else pip said).
    public static func installRefusal(_ output: HFOutput) -> HFError {
        let said = plain(output.err) + "\n" + plain(output.out)
        let lower = said.lowercased()
        func has(_ words: String...) -> Bool { words.contains { lower.contains($0) } }
        let instead = "The person installs the CLI in a terminal (`brew install huggingface-cli`, or `pipx install huggingface_hub`), then call `setup` again to read it back."
        if has("externally-managed-environment", "externally managed") {
            return .device("pip would not install into this Python: a package manager owns it (externally-managed-environment). \(instead)")
        }
        if has("no module named pip") {
            return .device("This Python has no pip to install the CLI with. \(instead)")
        }
        if has("max retries", "connection error", "connectionerror", "failed to establish", "name resolution", "nodename nor servname",
               "network is unreachable", "timed out", "temporary failure") {
            return .reach("pip could not reach the package index (\(clipped(said, to: 200))). Call `setup` again when this Mac is online.")
        }
        return .device("pip could not install huggingface_hub (\(clipped(said, to: 300))). \(instead)")
    }

    /// The folder pip put the CLI in when it warns that folder is not on the PATH.
    public static func offPath(_ output: HFOutput) -> String? {
        let said = plain(output.err) + "\n" + plain(output.out)
        guard let range = said.range(of: #"installed in '[^']+' which is not on PATH"#, options: .regularExpression) else { return nil }
        let quoted = said[range].split(separator: "'", omittingEmptySubsequences: false)
        return quoted.count >= 2 ? String(quoted[1]) : nil
    }

    /// The packages pip said an install left without what they require, from the block it prints after an install it
    /// still ends with status 0: `transformers 4.57.1 requires huggingface-hub<1.0,>=0.34.0, but you have
    /// huggingface-hub 1.9.0 which is incompatible.`, or `… requires x, which is not installed.`
    public static func conflicts(_ output: HFOutput) -> [HFPin] {
        let said = plain(output.err) + "\n" + plain(output.out)
        let pattern = #"^(\S+) (\S+) requires (.+?), (?:but you(?:'ll)? have \S+ \S+ which is incompatible|which is not installed)\.$"#
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return [] }
        var found: [HFPin] = []
        for line in said.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }) {
            guard let match = expression.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)), match.numberOfRanges == 4 else { continue }
            let part = { (index: Int) in Range(match.range(at: index), in: line).map { String(line[$0]) } ?? "" }
            let wants = part(3).split(separator: ";", maxSplits: 1).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? part(3)
            let pin = HFPin(name: part(1), version: part(2), wants: wants)
            if !found.contains(pin) { found.append(pin) }
        }
        return found
    }

    /// The first lines of a tool's words, short enough for a refusal.
    public static func clipped(_ text: String, to limit: Int = 400) -> String {
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("Usage:") && !$0.hasPrefix("Try '") }
        let joined = lines.joined(separator: " ")
        return joined.count > limit ? String(joined.prefix(limit)) + "…" : joined
    }
}
