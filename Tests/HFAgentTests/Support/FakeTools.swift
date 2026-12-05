import Foundation
import HFCore

/// A `hf` and a `python3` written for a test, a few lines of shell each, in a folder that goes first on a PATH. They
/// answer the recorded lines of the real tools with made-up names, so a call through the package runs real processes
/// and never the person's CLI or login.
enum FakeTools {
    static let record = #"{"ok": true, "value": {"id": "tidewater/sandpiper-mini", "private": false, "gated": false, "sha": "97f5bcd4bc4dee732fd03cacf4508dd78af309c5", "lastModified": "2026-11-01T09:01:00+00:00", "tags": ["mlx", "license:apache-2.0"], "license": "apache-2.0", "library": "mlx", "task": "text-generation", "autoMap": false, "usedStorage": 4321, "files": [{"path": "config.json", "size": 27, "blob": "0187f3b09d66cef7911083ad49f890f5a6589589", "sha256": null}, {"path": "model.safetensors", "size": 4096, "blob": "9489daea58cd41cb6ebe410aa8ea44cc44624bb1", "sha256": "828b2ae8cb2b4782b31e9713bc08d6e940c4f86705a13ae696622b24cd4179b1"}]}}"#

    /// Writes the two tools into a new folder and answers it. `FAKE_HF_SIGNED_OUT=1` in a call's environment makes
    /// the CLI answer as it does when nobody is signed in.
    static func folder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hf-tools-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let hf = """
            #!/bin/sh
            case "$1 $2" in
              "auth whoami")
                if [ -n "$FAKE_HF_SIGNED_OUT" ]; then echo "Error: Not logged in" >&2; exit 1; fi
                echo "user=mara orgs=tidewater,quill-press";;
              "version ") echo "1.9.0";;
              *) echo "Error: No such command '$1'." >&2; exit 2;;
            esac

            """
        let python = """
            #!/bin/sh
            cat >/dev/null
            cat <<'RECORD'
            \(record)
            RECORD

            """
        for (name, text) in [("hf", hf), ("python3", python)] {
            let file = folder.appendingPathComponent(name)
            try Data(text.utf8).write(to: file)
            chmod(file.path, 0o755)
        }
        return folder
    }

    /// This process's environment with the tools first on its PATH.
    static func environment(_ folder: URL, more: [String: String] = [:]) -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = folder.path + ":" + (environment["PATH"] ?? "/usr/bin:/bin")
        for (name, value) in more { environment[name] = value }
        return environment
    }
}

final class Lines: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    var all: [String] { lock.withLock { lines } }
    var say: @Sendable (String) -> Void { { [weak self] line in self?.lock.withLock { self?.lines.append(line) } } }
}
