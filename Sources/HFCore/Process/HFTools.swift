import Foundation

/// Where the two tools are, found on the PATH of the environment the agent was started in: never a path written
/// here. The Python is the one the `hf` on the PATH itself runs under when `hf` is a Python script (so it is certain
/// to have the library the CLI ships with), and otherwise the `python3` on the PATH.
public struct HFTools: Sendable, Equatable {
    public var hf: String
    public var python: String

    public init(hf: String, python: String) { self.hf = hf; self.python = python }

    public static func locate(environment: [String: String]) throws -> HFTools {
        guard let hf = find("hf", environment: environment) else { throw HFError.noCLI }
        guard let python = interpreter(of: hf, environment: environment) ?? find("python3", environment: environment) else {
            throw HFError.device("No `python3` is on this Mac's PATH, and the hub library the `hf` CLI ships with is read through it. Install Python 3, then call `setup` (or the person runs `pip install -U huggingface_hub`), then call again.")
        }
        return HFTools(hf: hf, python: python)
    }

    /// The Python `setup` installs the CLI with: the one the `hf` on the PATH runs under, so an update lands where the
    /// CLI reads its library, else the `python3` on the PATH. No `hf` is needed.
    public static func installer(environment: [String: String]) throws -> String {
        if let hf = find("hf", environment: environment), let python = interpreter(of: hf, environment: environment) { return python }
        guard let python = find("python3", environment: environment) else {
            throw HFError.device("No `python3` is on this Mac's PATH to install the `hf` CLI with. The person installs Python 3 (or the CLI itself, with `brew install huggingface-cli`), then call `setup` again.")
        }
        return python
    }

    /// The first executable of that name in the PATH's folders.
    public static func find(_ name: String, environment: [String: String]) -> String? {
        for folder in (environment["PATH"] ?? "").split(separator: ":") where !folder.isEmpty {
            let path = "\(folder)/\(name)"
            var isFolder: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), !isFolder.boolValue, FileManager.default.isExecutableFile(atPath: path) {
                return path
            }
        }
        return nil
    }

    /// The Python a script's first line names, when it names one: `#!/…/bin/python3.12`, or `#!/usr/bin/env python3`.
    static func interpreter(of script: String, environment: [String: String]) -> String? {
        guard let handle = FileHandle(forReadingAtPath: script) else { return nil }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 512), head.starts(with: Data("#!".utf8)),
              let line = String(decoding: head, as: UTF8.self).split(separator: "\n").first else { return nil }
        var words = line.dropFirst(2).split(separator: " ").map(String.init)
        if words.first.map({ ($0 as NSString).lastPathComponent }) == "env" { words.removeFirst() }
        guard let first = words.first, (first as NSString).lastPathComponent.hasPrefix("python") else { return nil }
        if first.hasPrefix("/") { return FileManager.default.isExecutableFile(atPath: first) ? first : nil }
        return find(first, environment: environment)
    }
}
