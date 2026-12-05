import XCTest
@testable import HFCore

/// A local folder read as an upload would send it, and its files hashed.
final class LocalTests: XCTestCase {
    func testAWalkLeavesOutWhatMacOSLeavesAndSaysSo() throws {
        let scratch = Scratch()
        let folder = modelFolder(scratch)
        let walk = try LocalFiles.walk(folder)
        XCTAssertEqual(walk.files.map(\.path), ["config.json", "model.safetensors", "tokenizer/tokenizer.json"])
        XCTAssertEqual(walk.leftOut, [".DS_Store", "._config.json", "tokenizer/._tokenizer.json"])
        XCTAssertEqual(walk.bytes, walk.files.reduce(0) { $0 + $1.size })
        XCTAssertEqual(walk.files[1].size, 2048)
    }

    func testAWalkSkipsGitAndTheDownloadsOwnNotes() throws {
        let scratch = Scratch()
        scratch.write("m/config.json", "{}")
        scratch.write("m/.git/config", "[core]")
        scratch.write("m/.cache/huggingface/download/config.json.metadata", "x")
        scratch.write("m/.cache/huggingface/.gitignore", "*")
        scratch.write("m/sub/.git/HEAD", "ref")
        let walk = try LocalFiles.walk(scratch.url("m"))
        XCTAssertEqual(walk.files.map(\.path), ["config.json"])
        XCTAssertEqual(walk.leftOut, [])
    }

    func testPatternsMatchAsTheCLIsIncludeDoes() throws {
        XCTAssertTrue(LocalFiles.matches("model.safetensors", "*.safetensors"))
        XCTAssertTrue(LocalFiles.matches("weights/model.safetensors", "*.safetensors"), "`*` crosses folders")
        XCTAssertTrue(LocalFiles.matches("tokenizer/tokenizer.json", "tokenizer/"))
        XCTAssertFalse(LocalFiles.matches("config.json", "*.safetensors"))
        XCTAssertFalse(LocalFiles.matches("sub/._x", "._*"), "why the upload excludes `*/._*` as well")
        XCTAssertTrue(LocalFiles.matches("sub/._x", "*/._*"))
        let scratch = Scratch()
        let folder = modelFolder(scratch)
        XCTAssertEqual(try LocalFiles.walk(folder, only: ["*.json"]).files.map(\.path), ["config.json", "tokenizer/tokenizer.json"])
        // What the upload tells the CLI to leave out covers every name the walk leaves out.
        for name in try LocalFiles.walk(folder).leftOut { XCTAssertTrue(Hub.excludes.contains { LocalFiles.matches(name, $0) }, name) }
    }

    func testASingleFileIsAWalkOfOne() throws {
        let scratch = Scratch()
        let file = scratch.write("notes/README.md", "# kelp\n")
        XCTAssertEqual(try LocalFiles.walk(file).files.map(\.path), ["README.md"])
        XCTAssertEqual(try LocalFiles.walk(scratch.write("notes/.DS_Store", "x")).leftOut, [".DS_Store"])
        XCTAssertThrowsError(try LocalFiles.walk(scratch.url("nowhere"))) { XCTAssertEqual(($0 as? HFError)?.kind, .call) }
    }

    func testAFilesTwoHashesAreTheOnesGitAndSHA256Give() throws {
        // `printf 'hello\n' | shasum -a 256`, and `printf 'hello\n' | git hash-object --stdin`.
        let hashes = Hashes.of(Data("hello\n".utf8))
        XCTAssertEqual(hashes.sha256, "5891b5b522d5df086d0ff0b110fbd9d21bb4fc7163af34d08286a2e846f6be03")
        XCTAssertEqual(hashes.blob, "ce013625030ba8dba906f756967f9e9ca394464a")
        XCTAssertEqual(hashes.size, 6)
        let scratch = Scratch()
        XCTAssertEqual(try Hashes.of(scratch.write("hello.txt", "hello\n")), hashes)
        XCTAssertEqual(Hashes.of(Data()).blob, "e69de29bb2d1d6434b8b29ae775ad8c2e48c5391")
    }

    func testAHubFileMatchesByTheHashTheHubStates() {
        let hashes = Hashes.of(Data("hello\n".utf8))
        XCTAssertTrue(hashes.matches(HubFile(path: "a", size: 6, sha256: hashes.sha256, blob: "the pointer's id, not the file's")))
        XCTAssertTrue(hashes.matches(HubFile(path: "a", size: 6, sha256: nil, blob: hashes.blob)))
        XCTAssertFalse(hashes.matches(HubFile(path: "a", size: 7, sha256: hashes.sha256)), "another size")
        XCTAssertFalse(hashes.matches(HubFile(path: "a", size: 6, sha256: String(repeating: "0", count: 64), blob: hashes.blob)), "the SHA-256 decides when the hub states one")
        XCTAssertFalse(hashes.matches(HubFile(path: "a", size: 6)), "no hash stated is no match")
    }

    func testAFoldersOwnLinkIsItsGitRemoteThenItsCard() {
        let scratch = Scratch()
        scratch.write("sandpiper-mini/.git/config", "[remote \"origin\"]\n\turl = https://huggingface.co/tidewater/sandpiper-mini\n\tfetch = +refs/heads/*:refs/remotes/origin/*\n")
        scratch.write("sandpiper-mini/README.md", "# sandpiper-mini\n\nBuilt on https://huggingface.co/openshore/gull-small.\n")
        XCTAssertEqual(FolderLink.read(scratch.url("sandpiper-mini")).map(\.repo.id), ["tidewater/sandpiper-mini"])

        scratch.write("kelp/README.md", "# kelp\n\nPublished at https://huggingface.co/quill-press/kelp, built on https://huggingface.co/openshore/gull-small.\n")
        XCTAssertEqual(FolderLink.read(scratch.url("kelp")).map(\.repo.id), ["quill-press/kelp"], "a card names its own repository, not its base model")

        scratch.write("tide-tables/README.md", "# datasets/tidewater/tide-tables\n")
        XCTAssertEqual(FolderLink.read(scratch.url("tide-tables")).map(\.repo), [RepoID(owner: "tidewater", name: "tide-tables", type: .dataset)])

        scratch.write("plain/README.md", "# A model\n\nNo links.\n")
        XCTAssertEqual(FolderLink.read(scratch.url("plain")), [])
        scratch.write("github/.git/config", "[remote \"origin\"]\n\turl = git@github.com:tidewater/sandpiper-mini.git\n")
        XCTAssertEqual(FolderLink.read(scratch.url("github")), [], "a remote elsewhere is no link to the hub")
    }

    func testTheRepositoriesAFolderNamesAreItsLinkAndWhatItsCardWrites() {
        let scratch = Scratch()
        let names = ["sandpiper-mini", "sandpiper-mini-8bit", "harbor-lights", "reef", "kelp"]
        scratch.write("quantised/README.md", "# sandpiper-mini, quantised\n\nThe eight-bit build is `tidewater/sandpiper-mini-8bit`; see https://huggingface.co/tidewater/harbor-lights. From openshore/reef.\n")
        XCTAssertEqual(FolderLink.names(scratch.url("quantised"), owner: "tidewater", among: names), ["sandpiper-mini-8bit", "harbor-lights"],
                       "`tidewater/sandpiper-mini` inside a longer name is not that name; another owner's is not tidewater's")
        scratch.write("kelp/.git/config", "[remote \"origin\"]\n\turl = https://huggingface.co/tidewater/kelp\n")
        XCTAssertEqual(FolderLink.names(scratch.url("kelp"), owner: "tidewater", among: names), ["kelp"])
        XCTAssertEqual(FolderLink.names(scratch.url("kelp"), owner: "quill-press", among: names), [])
        scratch.write("older/README.md", "Replaced tidewater/sandpiper-mini-8bit-old and Tidewater/Reef.\n")
        XCTAssertEqual(FolderLink.names(scratch.url("older"), owner: "tidewater", among: names), ["reef"], "case aside, the whole name")
    }
}
