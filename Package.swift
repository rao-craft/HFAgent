// swift-tools-version:6.0
// HFAgent: Hugging Face from a Granite host, as an agent package. One tool, `hf`, that looks (who is signed in, a
// repository's record with its files and hashes, an owner's repositories, a search, a folder checked against the hub)
// and acts (create, download, upload, a card, a mirror; a visibility change, a rename and a delete only on the
// person's own words). It runs the `hf` CLI found on the PATH, under the CLI's own login, and the hub library the CLI
// ships with for what the CLI has no command for. It lists all four phases of a host's work and says it needs the
// internet; in the two where nothing may change it only looks. The machinery is a library of its own, HFCore (no
// Granite), with every process behind one protocol so the tests answer with recorded outputs.

import PackageDescription

let package = Package(
    name: "HFAgent",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "HFAgent", targets: ["HFAgent"]),
        .library(name: "HFCore", targets: ["HFCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/riteshpakala/Granite.git", revision: "37777b76273e3d859389f639f18f9d8716f211ae"),
    ],
    targets: [
        // The machinery, extractable on its own: owner routing, the commands, their outputs read, hashing, the actions.
        // No Granite, no UI.
        .target(
            name: "HFCore",
            swiftSettings: [.swiftLanguageMode(.v6)]),
        .target(
            name: "HFAgent",
            dependencies: ["HFCore", .product(name: "GraniteAgents", package: "Granite")],
            swiftSettings: [.swiftLanguageMode(.v6)]),
        .testTarget(
            name: "HFCoreTests",
            dependencies: ["HFCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]),
        .testTarget(
            name: "HFAgentTests",
            dependencies: ["HFAgent", "HFCore", .product(name: "GraniteAgents", package: "Granite")],
            swiftSettings: [.swiftLanguageMode(.v6)]),
    ]
)
