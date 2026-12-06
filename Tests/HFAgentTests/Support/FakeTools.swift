import Foundation
import HFCore

/// A `hf` and a `python3` written for a test, a few lines of shell each, in a folder that goes first on a PATH. They
/// answer the recorded lines of the real tools with made-up names, so a call through the package runs real processes
/// and never the person's CLI, pip or login.
enum FakeTools {
    static let record = #"{"ok": true, "value": {"id": "tidewater/sandpiper-mini", "private": false, "gated": false, "sha": "97f5bcd4bc4dee732fd03cacf4508dd78af309c5", "lastModified": "2026-11-01T09:01:00+00:00", "tags": ["mlx", "license:apache-2.0"], "license": "apache-2.0", "library": "mlx", "task": "text-generation", "autoMap": false, "usedStorage": 4321, "files": [{"path": "config.json", "size": 27, "blob": "0187f3b09d66cef7911083ad49f890f5a6589589", "sha256": null}, {"path": "model.safetensors", "size": 4096, "blob": "9489daea58cd41cb6ebe410aa8ea44cc44624bb1", "sha256": "828b2ae8cb2b4782b31e9713bc08d6e940c4f86705a13ae696622b24cd4179b1"}]}}"#

    /// A token the fake hub takes. Made up: any token that starts `hf_` signs `mara` in, and any other is refused.
    static let token = "hf_MadeUpTokenForTheTestsOnly0123456789"

    /// The CLI. `FAKE_HF_SIGNED_OUT=1` in a call's environment makes it answer as it does when nobody is signed in,
    /// until a login writes `signed-in` beside it.
    static let hf = """
        #!/bin/sh
        here=$(cd "$(dirname "$0")" && pwd)
        case "$1 $2" in
          "auth whoami")
            if [ -f "$here/signed-in" ]; then echo "user=$(cat "$here/signed-in") orgs=tidewater,quill-press"; exit 0; fi
            if [ -n "$FAKE_HF_SIGNED_OUT" ]; then echo "Error: Not logged in" >&2; exit 1; fi
            echo "user=mara orgs=tidewater,quill-press";;
          "version ") echo "1.9.0";;
          *) echo "Error: No such command '$1'." >&2; exit 2;;
        esac

        """

    /// The Python: pip, which writes the CLI beside it; and the snippet, which answers by the `op` its request names
    /// (`pins`, run before pip, with no package that needs an older library).
    static let python = """
        #!/bin/sh
        here=$(cd "$(dirname "$0")" && pwd)
        if [ "$1 $2" = "-m pip" ]; then
          cat > "$here/hf" <<'CLI'
        \(hf)CLI
          chmod 755 "$here/hf"
          echo "Collecting huggingface_hub"
          echo "Successfully installed huggingface_hub-1.9.0"
          exit 0
        fi
        request=$(cat)
        case "$request" in
          *'"op":"library"'*) echo '{"ok": true, "value": "1.9.0"}';;
          *'"op":"pins"'*) echo '{"ok": true, "value": []}';;
          *'"op":"login"'*)
            case "$request" in
              *'"token":"hf_'*) echo mara > "$here/signed-in"; echo '{"ok": true, "value": {"user": "mara", "access": "write"}}';;
              *) echo '{"ok": true, "value": {"refused": "401 Client Error: Unauthorized for url: https://huggingface.co/api/whoami-v2. Invalid user token."}}';;
            esac;;
          *) cat <<'RECORD'
        \(record)
        RECORD
            ;;
        esac

        """

    /// Writes the tools into a new folder and answers it. With `cli: false` there is no `hf` until pip writes one.
    static func folder(cli: Bool = true) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hf-tools-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, text) in (cli ? [("hf", hf)] : []) + [("python3", python)] {
            let file = folder.appendingPathComponent(name)
            try Data(text.utf8).write(to: file)
            chmod(file.path, 0o755)
        }
        return folder
    }

    /// Forgets a login a test made, so the next test starts as the folder was written.
    static func signOut(_ folder: URL) { try? FileManager.default.removeItem(at: folder.appendingPathComponent("signed-in")) }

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
