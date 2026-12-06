import Foundation
import XCTest
@testable import HFCore

/// A made-up studio on a made-up hub: `mara`, signed in, who publishes to `tidewater` and `quill-press`; a few
/// repositories of theirs; and `openshore`, someone else, whose models are there to read and mirror.
struct World {
    let hub = FakeHub()
    let scratch = Scratch()
    /// The run, every outcome of it held to what its action declares.
    var run: HeldRun

    static let config = Data("{\"model_type\": \"gull\"}\n".utf8)

    init(limits: HFLimits = .standard) {
        var run = HFRun(runner: hub, support: scratch.url("support"), limits: limits)
        run.temporary = scratch.folder("tmp")
        run.now = { Date(timeIntervalSince1970: 1_796_000_000) }
        self.run = HeldRun(run: run)
        hub.seed("tidewater/sandpiper-mini", license: "apache-2.0", tags: ["mlx"], downloads: 412, files: [
            ".gitattributes": FakeHub.attributes, "README.md": Data("# sandpiper-mini\n".utf8), "config.json": Data("{\"model_type\": \"sandpiper\"}\n".utf8),
            "model.safetensors": FakeHub.bytes(4096, fill: 3)])
        hub.seed("tidewater/harbor-lights", private: true, license: "mit", files: [
            ".gitattributes": FakeHub.attributes, "README.md": Data("# harbor-lights\n".utf8), "model.safetensors": FakeHub.bytes(8192, fill: 5)])
        hub.seed("tidewater/tide-tables", type: .dataset, private: true, license: "cc-by-4.0", files: ["data/train.parquet": FakeHub.bytes(1024, fill: 7)])
        hub.seed("openshore/Gull_Small", license: "apache-2.0", downloads: 90210, files: [
            ".gitattributes": FakeHub.attributes, "README.md": Data("# Gull_Small\n".utf8), "config.json": Self.config, "model.safetensors": FakeHub.bytes(6144, fill: 11)])
        hub.seed("openshore/gull-custom", license: "apache-2.0", autoMap: true, downloads: 300, files: [
            "config.json": Self.config, "modeling_gull.py": Data("class GullModel:\n    pass\n".utf8), "model.safetensors": FakeHub.bytes(1024, fill: 13)])
        hub.seed("openshore/gull-pickle", license: "mit", downloads: 12, files: ["config.json": Self.config, "pytorch_model.bin": FakeHub.bytes(2048, fill: 17)])
        hub.seed("openshore/gull-unlicensed", license: nil, files: ["config.json": Self.config, "model.safetensors": FakeHub.bytes(1024, fill: 19)])
    }

    var routesFile: String { scratch.url("support/routes.json").path }

    /// What the hub holds at a repository's head, by path.
    func held(_ id: String, _ type: HFRepoType = .model) -> [String: Data] { hub.repo(id, type)?.head.files ?? [:] }
}
