import Foundation

/// Why a call was not answered: one of three kinds, each reason a sentence with its fix in it.
///
/// - `device`: this Mac lacks what the call needs (the `hf` command, a newer client, the hub library).
/// - `reach`: the hub did not let the call through (not signed in, no answer, the owner's storage is full, an upload
///   that did not land whole): nothing in the call is wrong, try again once the reason is gone.
/// - `call`: the call cannot be honoured as written (which owner, a branch where a commit is needed, a name that is
///   taken, an action that needs the person's words): the caller corrects it.
public struct HFError: Error, Sendable, Equatable, CustomStringConvertible {
    public enum Kind: String, Sendable { case device, reach, call }

    public var kind: Kind
    public var reasons: [String]

    public init(_ kind: Kind, _ reasons: [String]) { self.kind = kind; self.reasons = reasons }
    public init(_ kind: Kind, _ reason: String) { self.init(kind, [reason]) }

    public var description: String { reasons.joined(separator: "\n") }

    public static func device(_ reason: String) -> HFError { HFError(.device, reason) }
    public static func reach(_ reason: String) -> HFError { HFError(.reach, reason) }
    public static func call(_ reason: String) -> HFError { HFError(.call, reason) }

    /// The CLI is not on the PATH: `setup` installs it.
    public static let noCLI = HFError.device(
        "The `hf` command is not on this Mac's PATH. Call `setup` to install it (`pip install -U huggingface_hub`, or the person runs that in a terminal), then `login` if nobody is signed in, then call again.")

    /// No Python on the PATH can import the hub library the CLI ships with.
    public static func noLibrary(_ python: String, said: String) -> HFError {
        .device("`\(python)` cannot import `huggingface_hub`, the library the `hf` CLI ships with (\(said)). Call `setup` to install it, or the person runs `\(python) -m pip install -U huggingface_hub` in a terminal, then call again.")
    }

    /// Nobody is signed in: the fix is the CLI's own login, made by `login` or by the person, never a token in a call.
    public static let notSignedIn = HFError.reach(
        "Nobody is signed in to Hugging Face on this Mac. Call `login`: it signs the CLI in with the token the person enters into the host as `HF_TOKEN`, and asks them for one when there is none; or the person runs `hf auth login` in a terminal. Then call again. Never pass a token in a call.")

    /// Nobody is signed in, and the host holds a token for the agent: `login` signs in with it.
    public static let notSignedInHeld = HFError.reach(
        "Nobody is signed in to Hugging Face on this Mac, and the host holds `HF_TOKEN` for this agent. Call `login` to sign the CLI in with it, then call again. Never pass a token in a call.")

    /// A command that did not answer within its time limit, and was ended.
    public static func noAnswer(_ command: String, seconds: Double) -> HFError {
        .reach("`\(command)` did not answer in \(Int(seconds)) s and was ended. The hub may be slow or out of reach from this Mac: call again in a minute; if it repeats, run `\(command)` in a terminal to see what it waits on.")
    }
}
