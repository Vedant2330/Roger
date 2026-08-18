// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Roger",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(
            name: "Roger",
            targets: ["Roger"]
        ),
        .executable(
            name: "RogerTest",
            targets: ["RogerTest"]
        ),
        .executable(
            name: "RogerVoiceTest",
            targets: ["RogerVoiceTest"]
        ),
        .executable(
            name: "RogerCancellationTest",
            targets: ["RogerCancellationTest"]
        ),
        .executable(
            name: "RogerTTSTest",
            targets: ["RogerTTSTest"]
        ),
        .executable(
            name: "RogerLiveTTSTest",
            targets: ["RogerLiveTTSTest"]
        ),
        .executable(
            name: "RogerTaskModelTest",
            targets: ["RogerTaskModelTest"]
        )
    ],
    targets: [
        .target(
            name: "RogerCore",
            path: ".",
            exclude: [
                "README.md",
                "ARCHITECTURE.md",
                "ARCHITECTURE_CONVERSATIONAL_AGENT.md",
                "ROGER_HERMES_CLI_EMPIRICAL_AUDIT.md",
                "setup.sh",
                "Resources/Info.plist",
                "Roger",
                "App",
                "UI",
                "Tests"
            ],
            sources: [
                "Core",
                "Hermes",
                "Hotkey",
                "Services"
            ],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-framework", "-Xlinker", "Carbon"]),
                .unsafeFlags(["-Xlinker", "-framework", "-Xlinker", "Speech"]),
                .unsafeFlags(["-Xlinker", "-framework", "-Xlinker", "AVFoundation"])
            ]
        ),
        .executableTarget(
            name: "Roger",
            dependencies: ["RogerCore"],
            path: ".",
            exclude: [
                "README.md",
                "ARCHITECTURE.md",
                "ARCHITECTURE_CONVERSATIONAL_AGENT.md",
                "ROGER_HERMES_CLI_EMPIRICAL_AUDIT.md",
                "setup.sh",
                "Resources/Info.plist",
                "Core",
                "Hermes",
                "Hotkey",
                "Services",
                "Tests"
            ],
            sources: [
                "Roger",
                "App",
                "UI"
            ]
        ),
        .executableTarget(
            name: "RogerTest",
            dependencies: ["RogerCore"],
            path: "Tests",
            exclude: ["VoiceTests.swift", "CancellationTests.swift", "SpeechOutputTests.swift", "LiveElevenLabsTest.swift", "TaskModelTests.swift"],
            sources: [
                "IntegrationTest.swift"
            ]
        ),
        .executableTarget(
            name: "RogerVoiceTest",
            dependencies: ["RogerCore"],
            path: "Tests",
            exclude: ["IntegrationTest.swift", "CancellationTests.swift", "SpeechOutputTests.swift", "LiveElevenLabsTest.swift", "TaskModelTests.swift"],
            sources: [
                "VoiceTests.swift"
            ]
        ),
        .executableTarget(
            name: "RogerCancellationTest",
            dependencies: ["RogerCore"],
            path: "Tests",
            exclude: ["IntegrationTest.swift", "VoiceTests.swift", "SpeechOutputTests.swift", "LiveElevenLabsTest.swift", "TaskModelTests.swift"],
            sources: [
                "CancellationTests.swift"
            ]
        ),
        .executableTarget(
            name: "RogerTTSTest",
            dependencies: ["RogerCore"],
            path: "Tests",
            exclude: ["IntegrationTest.swift", "VoiceTests.swift", "CancellationTests.swift", "LiveElevenLabsTest.swift", "TaskModelTests.swift"],
            sources: [
                "SpeechOutputTests.swift"
            ]
        ),
        .executableTarget(
            name: "RogerLiveTTSTest",
            dependencies: ["RogerCore"],
            path: "Tests",
            exclude: ["IntegrationTest.swift", "VoiceTests.swift", "CancellationTests.swift", "SpeechOutputTests.swift", "TaskModelTests.swift"],
            sources: [
                "LiveElevenLabsTest.swift"
            ]
        ),
        .executableTarget(
            name: "RogerTaskModelTest",
            dependencies: ["RogerCore"],
            path: "Tests",
            exclude: ["IntegrationTest.swift", "VoiceTests.swift", "CancellationTests.swift", "SpeechOutputTests.swift", "LiveElevenLabsTest.swift"],
            sources: [
                "TaskModelTests.swift"
            ]
        )
    ]
)
