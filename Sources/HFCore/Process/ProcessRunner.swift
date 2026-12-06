import Foundation

/// Runs the core's commands as processes of their own: the tool found on the PATH, the agent's environment passed
/// through as it is, standard input closed (or fed what a snippet reads), and a time limit that ends a command which
/// does not answer.
///
/// PIN: THE LOGIN IS THE CLI'S. Nothing here reads, sets or removes `HF_TOKEN`, `HF_HOME` or `HF_ENDPOINT`: the
/// environment the agent was started in reaches the tool unchanged, so the tool signs in as the person's own
/// terminal does. The one variable added turns the progress bars off, so a long transfer's bars do not fill memory.
/// A token the host holds reaches a process only inside its standard input (`HFCommand.input`), never here.
public struct ProcessRunner: HFRunning {
    public let environment: [String: String]

    public init(environment: [String: String] = ProcessInfo.processInfo.environment) { self.environment = environment }

    public func locate(_ tool: HFCommand.Tool) -> String? {
        switch tool {
        case .hf: return HFTools.find("hf", environment: environment)
        case .python: return (try? HFTools.locate(environment: environment))?.python
        case .installer: return try? HFTools.installer(environment: environment)
        }
    }

    public func run(_ command: HFCommand) async throws -> HFOutput {
        let executable: String
        switch command.tool {
        case .hf:
            guard let hf = HFTools.find("hf", environment: environment) else { throw HFError.noCLI }
            executable = hf
        case .python: executable = try HFTools.locate(environment: environment).python
        case .installer: executable = try HFTools.installer(environment: environment)
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = command.arguments
        var passed = environment
        if passed["HF_HUB_DISABLE_PROGRESS_BARS"] == nil { passed["HF_HUB_DISABLE_PROGRESS_BARS"] = "1" }
        process.environment = passed
        if let directory = command.directory { process.currentDirectoryURL = URL(fileURLWithPath: directory, isDirectory: true) }
        let (out, err, input) = (Pipe(), Pipe(), Pipe())
        process.standardOutput = out
        process.standardError = err
        process.standardInput = input

        let ended = Ended()
        let finished = AsyncStream<Void> { continuation in
            process.terminationHandler = { _ in continuation.yield(); continuation.finish() }
        }
        do {
            try process.run()
        } catch {
            throw HFError.device("`\(process.executableURL?.path ?? command.said)` could not be started (\(error.localizedDescription)). Check that it is installed and may be run, then call again.")
        }
        // The pipes are read as they fill, on threads of their own, so a talkative command never blocks on a full one.
        let reading = (Collected(), Collected())
        let readers = [Thread { reading.0.keep(out.fileHandleForReading.readDataToEndOfFile()) },
                       Thread { reading.1.keep(err.fileHandleForReading.readDataToEndOfFile()) }]
        readers.forEach { $0.start() }
        let feeding = input.fileHandleForWriting
        let fed = command.input
        Thread {
            if let fed { try? feeding.write(contentsOf: fed) }
            try? feeding.close()
        }.start()

        let limit = Task {
            try await Task.sleep(nanoseconds: UInt64(max(0.1, command.seconds) * 1_000_000_000))
            ended.mark()
            Self.end(process)
        }
        await withTaskCancellationHandler {
            for await _ in finished {}
        } onCancel: {
            Self.end(process)
        }
        limit.cancel()
        if Task.isCancelled { throw CancellationError() }
        if ended.isMarked { throw HFError.noAnswer(command.said, seconds: command.seconds) }
        // A command that has exited has said all it will; a child it left holding a pipe is not waited on for long.
        reading.0.wait(seconds: 5)
        reading.1.wait(seconds: 5)
        return HFOutput(status: process.terminationStatus, out: reading.0.text, err: reading.1.text)
    }

    /// Asked to stop, then stopped: a command that ignores the first is not left running.
    static func end(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()
        let pid = process.processIdentifier
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) { if process.isRunning { kill(pid, SIGKILL) } }
    }
}

/// What a pipe said, kept by the thread that read it.
private final class Collected: @unchecked Sendable {
    private let lock = NSCondition()
    private var data: Data?

    func keep(_ read: Data) { lock.lock(); data = read; lock.broadcast(); lock.unlock() }

    func wait(seconds: Double) {
        let until = Date().addingTimeInterval(seconds)
        lock.lock()
        while data == nil, lock.wait(until: until) {}
        lock.unlock()
    }

    var text: String { lock.lock(); defer { lock.unlock() }; return String(decoding: data ?? Data(), as: UTF8.self) }
}

/// Whether the time limit, and not the command, ended the process.
private final class Ended: @unchecked Sendable {
    private let lock = NSLock()
    private var marked = false

    func mark() { lock.withLock { marked = true } }
    var isMarked: Bool { lock.withLock { marked } }
}
