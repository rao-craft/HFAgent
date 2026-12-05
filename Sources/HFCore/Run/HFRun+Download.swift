import Foundation

extension HFRun {
    /// A repository's files at one commit, into a folder of this Mac. They land in a folder beside the one asked for
    /// (`<into>.partial`), are checked there against the hub's record, and only then take the name asked for: a
    /// folder with that name is always a whole download.
    func download(_ request: HFRequest, progress: @Sendable (String) -> Void) async throws -> HFOutcome {
        let account = try await hub.whoami()
        guard let said = request.repo, !said.isEmpty else {
            throw HFError.call("`download` needs `repo`: `owner/name` or a huggingface.co link.")
        }
        let resolved = try await resolve(request, account: account, strict: true, linked: false)
        guard let repo = resolved.repo else {
            throw HFError.call("`download` needs `repo` as `owner/name`: \"\(said)\" names no owner.")
        }
        let record = try await pinned(repo, request.revision, for: .download)
        let wanted = record.files.filter { LocalFiles.wanted($0.path, only: request.files) }
        guard !wanted.isEmpty else {
            throw HFError.call("\(repo.id) at \(record.commit.prefix(7)) holds no file that matches `files` (\(request.files.joined(separator: ", "))). `show` lists what it holds.")
        }
        let into: URL
        if let asked = request.into, !asked.isEmpty { into = request.resolved(asked) } else if let directory = request.directory {
            into = URL(fileURLWithPath: directory, isDirectory: true).appendingPathComponent(repo.name).standardizedFileURL
        } else {
            throw HFError.call("`download` needs `into`: the folder the files land in.")
        }
        let manager = FileManager.default
        var isFolder: ObjCBool = false
        if manager.fileExists(atPath: into.path, isDirectory: &isFolder) {
            let held = isFolder.boolValue ? ((try? manager.contentsOfDirectory(atPath: into.path)) ?? []).filter { $0 != ".DS_Store" } : [into.lastPathComponent]
            guard held.isEmpty else {
                throw HFError.call("\(into.path) already holds files, and a download never writes over a folder. `verify` it against \(repo.id) if it is an earlier download, or call again with another `into`.")
            }
        }
        let partial = URL(fileURLWithPath: into.path + ".partial", isDirectory: true)
        let bytes = wanted.reduce(Int64(0)) { $0 + $1.size }
        do {
            try manager.createDirectory(at: partial, withIntermediateDirectories: true)
        } catch {
            throw HFError.call("\(partial.path) could not be made (\(error.localizedDescription)). Give `into` as a folder this Mac may write.")
        }
        progress("Downloading \(wanted.count) files (\(Sizes.said(bytes))) of \(repo.id) at \(record.commit.prefix(7))")
        try await hub.download(repo, revision: record.commit, into: partial, only: request.files, bytes: bytes)

        progress("Checking \(wanted.count) files against the hub's record")
        var files: [HFFile] = []
        var wrong: [String] = []
        for file in wanted {
            try Task.checkCancellation()
            let url = partial.appendingPathComponent(file.path)
            guard manager.fileExists(atPath: url.path) else { wrong.append(file.path); continue }
            let hash = try Hashes.of(url)
            if hash.matches(file) { files.append(HFFile(path: file.path, size: hash.size, sha256: hash.sha256, state: .matched)) } else { wrong.append(file.path) }
        }
        guard wrong.isEmpty else {
            throw HFError.reach("The download of \(repo.id) did not land whole: \(wrong.count) of \(wanted.count) files are missing or hold other bytes (\(Sizes.named(wrong))). What arrived is kept in \(partial.path): call `download` again and it goes on from there.")
        }
        do {
            if manager.fileExists(atPath: into.path) {
                // Empty but for Finder's notes: checked above.
                try? manager.removeItem(at: into.appendingPathComponent(".DS_Store"))
                guard rmdir(into.path) == 0 else { throw CocoaError(.fileWriteFileExists) }
            }
            try manager.moveItem(at: partial, to: into)
        } catch {
            throw HFError.call("The download is whole in \(partial.path), and could not take the name \(into.path) (\(error.localizedDescription)). Move it by hand, or call again with another `into`.")
        }

        var outcome = HFOutcome(action: .download)
        outcome.user = account.user
        fill(&outcome, repo, record)
        outcome.into = into.path
        outcome.files = files
        outcome.whole = true
        outcome.notes = ["\(files.count) files of \(repo.id) at commit \(record.commit) are in \(into.path), each checked against the hub's size and hash (\(Sizes.said(bytes))).",
                         "The folder also holds `.cache/huggingface`, the CLI's own notes on the download: it is never uploaded or checked."]
        outcome.notes += Self.reading(record).dropFirst()
        outcome.paths = files.map { into.appendingPathComponent($0.path).path }
        outcome.made = [HFMade(kind: .download, name: "\(repo.id)@\(record.commit)", state: .written)]
        outcome.made += files.map { HFMade(kind: .file, name: $0.path, state: .written, path: into.appendingPathComponent($0.path).path) }
        outcome.expected = [HFExpected(kind: .download, name: "\(repo.id)@\(record.commit)")]
        try finish(&outcome, keep: route(repo, folder: into, commit: record.commit))
        return outcome
    }
}
