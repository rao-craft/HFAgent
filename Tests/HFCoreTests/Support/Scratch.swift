import Foundation
import XCTest
@testable import HFCore

/// A folder of a test's own, removed when the test ends.
final class Scratch {
    let root: URL

    init(_ name: String = "hf-agent") {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(UUID().uuidString)", isDirectory: true).standardizedFileURL
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    func url(_ path: String) -> URL { root.appendingPathComponent(path) }

    @discardableResult
    func write(_ path: String, _ data: Data) -> URL {
        let file = url(path)
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file)
        return file
    }

    @discardableResult
    func write(_ path: String, _ text: String) -> URL { write(path, Data(text.utf8)) }

    func folder(_ path: String) -> URL {
        let folder = url(path)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: url(path).path) }
}

/// The refusal a call threw, or a failure when it answered.
func refusal(_ work: @autoclosure () async throws -> HFOutcome, file: StaticString = #filePath, line: UInt = #line) async -> HFError {
    do {
        let outcome = try await work()
        XCTFail("answered instead of refusing: \(outcome.notes)", file: file, line: line)
    } catch let error as HFError {
        return error
    } catch {
        XCTFail("threw \(error)", file: file, line: line)
    }
    return HFError(.call, [])
}

/// A small model folder: a config, a tokenizer, weights, and what macOS leaves beside them.
func modelFolder(_ scratch: Scratch, _ name: String = "sandpiper-mini", weights: UInt8 = 3) -> URL {
    scratch.write("\(name)/config.json", "{\"model_type\": \"sandpiper\"}\n")
    scratch.write("\(name)/tokenizer/tokenizer.json", "{\"version\": \"1.0\"}\n")
    scratch.write("\(name)/model.safetensors", FakeHub.bytes(2048, fill: weights))
    scratch.write("\(name)/._config.json", "finder")
    scratch.write("\(name)/.DS_Store", "finder")
    scratch.write("\(name)/tokenizer/._tokenizer.json", "finder")
    return scratch.url(name)
}
