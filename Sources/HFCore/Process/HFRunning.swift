import Foundation

/// One command the core runs: the `hf` CLI, a Python that has the hub library, or the Python that installs them. Its
/// words are an argument list, never a shell line, and what a snippet needs to know rides `input` (its standard
/// input), so nothing a person or a model wrote is ever read as code or as a flag of the shell, and a token the host
/// holds is never an argument.
public struct HFCommand: Sendable, Equatable {
    /// `hf`: the CLI on the PATH. `python`: the Python the CLI runs under, which has its hub library. `installer`: the
    /// same Python when there is a CLI, else the `python3` on the PATH: what `setup` runs pip with.
    public enum Tool: String, Sendable { case hf, python, installer }

    public var tool: Tool
    public var arguments: [String]
    /// What the command reads on standard input; nil closes it at once, so nothing can wait for a person.
    public var input: Data?
    /// The folder it runs in; nil is the caller's.
    public var directory: String?
    /// How long it may take before it is ended.
    public var seconds: Double

    public init(_ tool: Tool, _ arguments: [String], input: Data? = nil, directory: String? = nil, seconds: Double) {
        self.tool = tool; self.arguments = arguments; self.input = input; self.directory = directory; self.seconds = seconds
    }

    /// The command as a person would type it, for a refusal: the tool and its first words, no snippet.
    public var said: String {
        switch tool {
        case .hf: return (["hf"] + arguments.prefix(2).filter { !$0.hasPrefix("-") }).joined(separator: " ")
        case .python: return "python3 (huggingface_hub)"
        case .installer: return arguments.first == "-c" ? "python3 (installed packages)" : (["python3"] + arguments.prefix(3)).joined(separator: " ")
        }
    }
}

/// What a command answered.
public struct HFOutput: Sendable, Equatable {
    public var status: Int32
    public var out: String
    public var err: String

    public init(status: Int32 = 0, out: String = "", err: String = "") { self.status = status; self.out = out; self.err = err }
}

/// Runs the core's commands. The one door to a process: `ProcessRunner` runs them for real, and a test answers with
/// recorded outputs.
///
/// A runner throws `HFError.noCLI` (or its Python twin) when the tool is not there, and `HFError.noAnswer` when the
/// command did not answer in its time; whatever a command printed and its exit status come back as they are.
public protocol HFRunning: Sendable {
    func run(_ command: HFCommand) async throws -> HFOutput
    /// Where a command of `tool` would run from, as `run` finds it; nil when it is not there.
    func locate(_ tool: HFCommand.Tool) -> String?
}
