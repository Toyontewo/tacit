// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TacitKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(
            name: "TacitKit",
            targets: ["TacitCore", "TacitEngine", "TacitAudio", "TacitProviders", "TacitKnowledge", "TacitHistory"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift", from: "7.12.1"),
    ],
    targets: [
        // Models and protocols shared by everything. No framework dependencies beyond Foundation/Security.
        .target(name: "TacitCore"),
        // Pure logic: transcript assembly, latency, echo marking, advice engine, simulation.
        // Ships the default call-type configs and sample transcripts.
        .target(
            name: "TacitEngine",
            dependencies: ["TacitCore"],
            resources: [.copy("Resources/CallTypes"), .copy("Resources/Fixtures")]
        ),
        // Mic + system audio capture and PCM conversion.
        .target(name: "TacitAudio", dependencies: ["TacitCore"]),
        // Network clients for STT and LLM providers.
        .target(name: "TacitProviders", dependencies: ["TacitCore"]),
        // Knowledge base: SQLite (GRDB, FTS5) store, on-device embeddings, hybrid retrieval.
        .target(
            name: "TacitKnowledge",
            dependencies: ["TacitCore", "TacitEngine", .product(name: "GRDB", package: "GRDB.swift")]
        ),

        // Saved calls (GRDB, own file).
        .target(name: "TacitHistory", dependencies: ["TacitCore", "TacitEngine", .product(name: "GRDB", package: "GRDB.swift")]),

        .testTarget(name: "TacitCoreTests", dependencies: ["TacitCore"]),
        .testTarget(name: "TacitEngineTests", dependencies: ["TacitEngine"]),
        .testTarget(name: "TacitAudioTests", dependencies: ["TacitAudio"]),
        .testTarget(name: "TacitProvidersTests", dependencies: ["TacitProviders"]),
        .testTarget(name: "TacitKnowledgeTests", dependencies: ["TacitKnowledge"]),
        .testTarget(name: "TacitHistoryTests", dependencies: ["TacitHistory", "TacitEngine"]),
        // Hits real provider APIs with keys from the Keychain. Opt in with TACIT_LIVE_TESTS=1.
        .testTarget(name: "LiveTests", dependencies: ["TacitCore", "TacitAudio", "TacitEngine", "TacitProviders", "TacitKnowledge", "TacitHistory"]),
    ]
)
