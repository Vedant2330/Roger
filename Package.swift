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
        ),
        .executable(
            name: "RogerAsyncTransportTest",
            targets: ["RogerAsyncTransportTest"]
        ),
        .executable(
            name: "RogerTaskManagerTest",
            targets: ["RogerTaskManagerTest"]
        ),
        .executable(
            name: "RogerIntentRouterTest",
            targets: ["RogerIntentRouterTest"]
        ),
        .executable(
            name: "RogerConversationControllerTest",
            targets: ["RogerConversationControllerTest"]
        ),
        .executable(
            name: "RogerClarificationRoutingTest",
            targets: ["RogerClarificationRoutingTest"]
        ),
        .executable(
            name: "RogerConfirmationRoutingTest",
            targets: ["RogerConfirmationRoutingTest"]
        ),
        .executable(
            name: "RogerPermissionRoutingTest",
            targets: ["RogerPermissionRoutingTest"]
        ),
        .executable(
            name: "RogerPhaseFIntegrationTest",
            targets: ["RogerPhaseFIntegrationTest"]
        ),
        .executable(
            name: "RogerTimeoutWarningTest",
            targets: ["RogerTimeoutWarningTest"]
        ),
        .executable(
            name: "RogerKokoroTest",
            targets: ["RogerKokoroTest"]
        ),
        .executable(
            name: "RogerConversationalEngineTest",
            targets: ["RogerConversationalEngineTest"]
        ),
        .executable(
            name: "RogerSmokeTest",
            targets: ["RogerSmokeTest"]
        ),
        .executable(
            name: "RogerPhaseG2Test",
            targets: ["RogerPhaseG2Test"]
        )
    ],
    targets: [
        .target(
            name: "RogerCore",
            path: ".",
            exclude: [
                "README.md",
                "ARCHITECTURE.md",
                "ARCHITECTURE_ADAPTIVE_ROUTING.md",
                "ARCHITECTURE_CONVERSATIONAL_AGENT.md",
                "ARCHITECTURE_CONVERSATIONAL_CORE.md",
                "ROGER_HERMES_CLI_EMPIRICAL_AUDIT.md",
                "ROGER_MASTER_CONTEXT.md",
                "setup.sh",
                "Resources/Info.plist",
                "Roger",
                "App",
                "UI",
                "Tests",
                "Hermes/kokoro_worker.py"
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
                "ARCHITECTURE_ADAPTIVE_ROUTING.md",
                "ARCHITECTURE_CONVERSATIONAL_AGENT.md",
                "ARCHITECTURE_CONVERSATIONAL_CORE.md",
                "ROGER_HERMES_CLI_EMPIRICAL_AUDIT.md",
                "ROGER_MASTER_CONTEXT.md",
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
            exclude: ["VoiceTests.swift", "CancellationTests.swift", "SpeechOutputTests.swift", "LiveElevenLabsTest.swift", "TaskModelTests.swift", "AsyncTransportTests.swift", "TaskManagerTests.swift", "IntentRouterTests.swift", "ConversationControllerTests.swift", "ClarificationRoutingTests.swift", "ConfirmationRoutingTests.swift", "PermissionRoutingTests.swift", "PhaseFIntegrationTests.swift", "TimeoutWarningTests.swift", "KokoroTests.swift", "ConversationalEngineTests.swift", "SmokeTest.swift", "PhaseG2Tests.swift"],
            sources: [
                "IntegrationTest.swift"
            ]
        ),
        .executableTarget(
            name: "RogerVoiceTest",
            dependencies: ["RogerCore"],
            path: "Tests",
            exclude: ["IntegrationTest.swift", "CancellationTests.swift", "SpeechOutputTests.swift", "LiveElevenLabsTest.swift", "TaskModelTests.swift", "AsyncTransportTests.swift", "TaskManagerTests.swift", "IntentRouterTests.swift", "ConversationControllerTests.swift", "ClarificationRoutingTests.swift", "ConfirmationRoutingTests.swift", "PermissionRoutingTests.swift", "PhaseFIntegrationTests.swift", "TimeoutWarningTests.swift", "KokoroTests.swift", "ConversationalEngineTests.swift", "SmokeTest.swift", "PhaseG2Tests.swift"],
            sources: [
                "VoiceTests.swift"
            ]
        ),
        .executableTarget(
            name: "RogerCancellationTest",
            dependencies: ["RogerCore"],
            path: "Tests",
            exclude: ["IntegrationTest.swift", "VoiceTests.swift", "SpeechOutputTests.swift", "LiveElevenLabsTest.swift", "TaskModelTests.swift", "AsyncTransportTests.swift", "TaskManagerTests.swift", "IntentRouterTests.swift", "ConversationControllerTests.swift", "ClarificationRoutingTests.swift", "ConfirmationRoutingTests.swift", "PermissionRoutingTests.swift", "PhaseFIntegrationTests.swift", "TimeoutWarningTests.swift", "KokoroTests.swift", "ConversationalEngineTests.swift", "SmokeTest.swift", "PhaseG2Tests.swift"],
            sources: [
                "CancellationTests.swift"
            ]
        ),
        .executableTarget(
            name: "RogerTTSTest",
            dependencies: ["RogerCore"],
            path: "Tests",
            exclude: ["IntegrationTest.swift", "VoiceTests.swift", "CancellationTests.swift", "LiveElevenLabsTest.swift", "TaskModelTests.swift", "AsyncTransportTests.swift", "TaskManagerTests.swift", "IntentRouterTests.swift", "ConversationControllerTests.swift", "ClarificationRoutingTests.swift", "ConfirmationRoutingTests.swift", "PermissionRoutingTests.swift", "PhaseFIntegrationTests.swift", "TimeoutWarningTests.swift", "KokoroTests.swift", "ConversationalEngineTests.swift", "SmokeTest.swift", "PhaseG2Tests.swift"],
            sources: [
                "SpeechOutputTests.swift"
            ]
        ),
        .executableTarget(
            name: "RogerLiveTTSTest",
            dependencies: ["RogerCore"],
            path: "Tests",
            exclude: ["IntegrationTest.swift", "VoiceTests.swift", "CancellationTests.swift", "SpeechOutputTests.swift", "TaskModelTests.swift", "AsyncTransportTests.swift", "TaskManagerTests.swift", "IntentRouterTests.swift", "ConversationControllerTests.swift", "ClarificationRoutingTests.swift", "ConfirmationRoutingTests.swift", "PermissionRoutingTests.swift", "PhaseFIntegrationTests.swift", "TimeoutWarningTests.swift", "KokoroTests.swift", "ConversationalEngineTests.swift", "SmokeTest.swift", "PhaseG2Tests.swift"],
            sources: [
                "LiveElevenLabsTest.swift"
            ]
        ),
        .executableTarget(
            name: "RogerTaskModelTest",
            dependencies: ["RogerCore"],
            path: "Tests",
            exclude: ["IntegrationTest.swift", "VoiceTests.swift", "CancellationTests.swift", "SpeechOutputTests.swift", "LiveElevenLabsTest.swift", "AsyncTransportTests.swift", "TaskManagerTests.swift", "IntentRouterTests.swift", "ConversationControllerTests.swift", "ClarificationRoutingTests.swift", "ConfirmationRoutingTests.swift", "PermissionRoutingTests.swift", "PhaseFIntegrationTests.swift", "TimeoutWarningTests.swift", "KokoroTests.swift", "ConversationalEngineTests.swift", "SmokeTest.swift", "PhaseG2Tests.swift"],
            sources: [
                "TaskModelTests.swift"
            ]
        ),
        .executableTarget(
            name: "RogerAsyncTransportTest",
            dependencies: ["RogerCore"],
            path: "Tests",
            exclude: ["IntegrationTest.swift", "VoiceTests.swift", "CancellationTests.swift", "SpeechOutputTests.swift", "LiveElevenLabsTest.swift", "TaskModelTests.swift", "TaskManagerTests.swift", "IntentRouterTests.swift", "ConversationControllerTests.swift", "ClarificationRoutingTests.swift", "ConfirmationRoutingTests.swift", "PermissionRoutingTests.swift", "PhaseFIntegrationTests.swift", "TimeoutWarningTests.swift", "KokoroTests.swift", "ConversationalEngineTests.swift", "SmokeTest.swift", "PhaseG2Tests.swift"],
            sources: [
                "AsyncTransportTests.swift"
            ]
        ),
        .executableTarget(
            name: "RogerTaskManagerTest",
            dependencies: ["RogerCore"],
            path: "Tests",
            exclude: ["IntegrationTest.swift", "VoiceTests.swift", "CancellationTests.swift", "SpeechOutputTests.swift", "LiveElevenLabsTest.swift", "TaskModelTests.swift", "AsyncTransportTests.swift", "IntentRouterTests.swift", "ConversationControllerTests.swift", "ClarificationRoutingTests.swift", "ConfirmationRoutingTests.swift", "PermissionRoutingTests.swift", "PhaseFIntegrationTests.swift", "TimeoutWarningTests.swift", "KokoroTests.swift", "ConversationalEngineTests.swift", "SmokeTest.swift", "PhaseG2Tests.swift"],
            sources: [
                "TaskManagerTests.swift"
            ]
        ),
        .executableTarget(
            name: "RogerIntentRouterTest",
            dependencies: ["RogerCore"],
            path: "Tests",
            exclude: ["IntegrationTest.swift", "VoiceTests.swift", "CancellationTests.swift", "SpeechOutputTests.swift", "LiveElevenLabsTest.swift", "TaskModelTests.swift", "AsyncTransportTests.swift", "TaskManagerTests.swift", "ConversationControllerTests.swift", "ClarificationRoutingTests.swift", "ConfirmationRoutingTests.swift", "PermissionRoutingTests.swift", "PhaseFIntegrationTests.swift", "TimeoutWarningTests.swift", "KokoroTests.swift", "ConversationalEngineTests.swift", "SmokeTest.swift", "PhaseG2Tests.swift"],
            sources: [
                "IntentRouterTests.swift"
            ]
        ),
        .executableTarget(
            name: "RogerConversationControllerTest",
            dependencies: ["RogerCore"],
            path: "Tests",
            exclude: ["IntegrationTest.swift", "VoiceTests.swift", "CancellationTests.swift", "SpeechOutputTests.swift", "LiveElevenLabsTest.swift", "TaskModelTests.swift", "AsyncTransportTests.swift", "TaskManagerTests.swift", "IntentRouterTests.swift", "ClarificationRoutingTests.swift", "ConfirmationRoutingTests.swift", "PermissionRoutingTests.swift", "PhaseFIntegrationTests.swift", "TimeoutWarningTests.swift", "KokoroTests.swift", "ConversationalEngineTests.swift", "SmokeTest.swift", "PhaseG2Tests.swift"],
            sources: [
                "ConversationControllerTests.swift"
            ]
        ),
        .executableTarget(
            name: "RogerClarificationRoutingTest",
            dependencies: ["RogerCore"],
            path: "Tests",
            exclude: ["IntegrationTest.swift", "VoiceTests.swift", "CancellationTests.swift", "SpeechOutputTests.swift", "LiveElevenLabsTest.swift", "TaskModelTests.swift", "AsyncTransportTests.swift", "TaskManagerTests.swift", "IntentRouterTests.swift", "ConversationControllerTests.swift", "ConfirmationRoutingTests.swift", "PermissionRoutingTests.swift", "PhaseFIntegrationTests.swift", "TimeoutWarningTests.swift", "KokoroTests.swift", "ConversationalEngineTests.swift", "SmokeTest.swift", "PhaseG2Tests.swift"],
            sources: [
                "ClarificationRoutingTests.swift"
            ]
        ),
        .executableTarget(
            name: "RogerConfirmationRoutingTest",
            dependencies: ["RogerCore"],
            path: "Tests",
            exclude: ["IntegrationTest.swift", "VoiceTests.swift", "CancellationTests.swift", "SpeechOutputTests.swift", "LiveElevenLabsTest.swift", "TaskModelTests.swift", "AsyncTransportTests.swift", "TaskManagerTests.swift", "IntentRouterTests.swift", "ConversationControllerTests.swift", "ClarificationRoutingTests.swift", "PermissionRoutingTests.swift", "PhaseFIntegrationTests.swift", "TimeoutWarningTests.swift", "KokoroTests.swift", "ConversationalEngineTests.swift", "SmokeTest.swift", "PhaseG2Tests.swift"],
            sources: [
                "ConfirmationRoutingTests.swift"
            ]
        ),
        .executableTarget(
            name: "RogerPermissionRoutingTest",
            dependencies: ["RogerCore"],
            path: "Tests",
            exclude: ["IntegrationTest.swift", "VoiceTests.swift", "CancellationTests.swift", "SpeechOutputTests.swift", "LiveElevenLabsTest.swift", "TaskModelTests.swift", "AsyncTransportTests.swift", "TaskManagerTests.swift", "IntentRouterTests.swift", "ConversationControllerTests.swift", "ClarificationRoutingTests.swift", "ConfirmationRoutingTests.swift", "PhaseFIntegrationTests.swift", "TimeoutWarningTests.swift", "KokoroTests.swift", "ConversationalEngineTests.swift", "SmokeTest.swift", "PhaseG2Tests.swift"],
            sources: [
                "PermissionRoutingTests.swift"
            ]
        ),
        .executableTarget(
            name: "RogerPhaseFIntegrationTest",
            dependencies: ["RogerCore"],
            path: "Tests",
            exclude: ["IntegrationTest.swift", "VoiceTests.swift", "CancellationTests.swift", "SpeechOutputTests.swift", "LiveElevenLabsTest.swift", "TaskModelTests.swift", "AsyncTransportTests.swift", "TaskManagerTests.swift", "IntentRouterTests.swift", "ConversationControllerTests.swift", "ClarificationRoutingTests.swift", "ConfirmationRoutingTests.swift", "PermissionRoutingTests.swift", "TimeoutWarningTests.swift", "KokoroTests.swift", "ConversationalEngineTests.swift", "SmokeTest.swift", "PhaseG2Tests.swift"],
            sources: [
                "PhaseFIntegrationTests.swift"
            ]
        ),
        .executableTarget(
            name: "RogerTimeoutWarningTest",
            dependencies: ["RogerCore"],
            path: "Tests",
            exclude: ["IntegrationTest.swift", "VoiceTests.swift", "CancellationTests.swift", "SpeechOutputTests.swift", "LiveElevenLabsTest.swift", "TaskModelTests.swift", "AsyncTransportTests.swift", "TaskManagerTests.swift", "IntentRouterTests.swift", "ConversationControllerTests.swift", "ClarificationRoutingTests.swift", "ConfirmationRoutingTests.swift", "PermissionRoutingTests.swift", "PhaseFIntegrationTests.swift", "KokoroTests.swift", "ConversationalEngineTests.swift", "SmokeTest.swift", "PhaseG2Tests.swift"],
            sources: [
                "TimeoutWarningTests.swift"
            ]
        ),
        .executableTarget(
            name: "RogerKokoroTest",
            dependencies: ["RogerCore"],
            path: "Tests",
            exclude: ["IntegrationTest.swift", "VoiceTests.swift", "CancellationTests.swift", "SpeechOutputTests.swift", "LiveElevenLabsTest.swift", "TaskModelTests.swift", "AsyncTransportTests.swift", "TaskManagerTests.swift", "IntentRouterTests.swift", "ConversationControllerTests.swift", "ClarificationRoutingTests.swift", "ConfirmationRoutingTests.swift", "PermissionRoutingTests.swift", "PhaseFIntegrationTests.swift", "TimeoutWarningTests.swift", "ConversationalEngineTests.swift", "SmokeTest.swift", "PhaseG2Tests.swift"],
            sources: [
                "KokoroTests.swift"
            ]
        ),
        .executableTarget(
            name: "RogerConversationalEngineTest",
            dependencies: ["RogerCore"],
            path: "Tests",
            exclude: ["IntegrationTest.swift", "VoiceTests.swift", "CancellationTests.swift", "SpeechOutputTests.swift", "LiveElevenLabsTest.swift", "TaskModelTests.swift", "AsyncTransportTests.swift", "TaskManagerTests.swift", "IntentRouterTests.swift", "ConversationControllerTests.swift", "ClarificationRoutingTests.swift", "ConfirmationRoutingTests.swift", "PermissionRoutingTests.swift", "PhaseFIntegrationTests.swift", "TimeoutWarningTests.swift", "KokoroTests.swift", "SmokeTest.swift", "PhaseG2Tests.swift"],
            sources: [
                "ConversationalEngineTests.swift"
            ]
        ),
        .executableTarget(
            name: "RogerSmokeTest",
            dependencies: ["RogerCore"],
            path: "Tests",
            exclude: ["IntegrationTest.swift", "VoiceTests.swift", "CancellationTests.swift", "SpeechOutputTests.swift", "LiveElevenLabsTest.swift", "TaskModelTests.swift", "AsyncTransportTests.swift", "TaskManagerTests.swift", "IntentRouterTests.swift", "ConversationControllerTests.swift", "ClarificationRoutingTests.swift", "ConfirmationRoutingTests.swift", "PermissionRoutingTests.swift", "PhaseFIntegrationTests.swift", "TimeoutWarningTests.swift", "KokoroTests.swift", "ConversationalEngineTests.swift", "PhaseG2Tests.swift"],
            sources: [
                "SmokeTest.swift"
            ]
        ),
        .executableTarget(
            name: "RogerPhaseG2Test",
            dependencies: ["RogerCore"],
            path: "Tests",
            exclude: ["IntegrationTest.swift", "VoiceTests.swift", "CancellationTests.swift", "SpeechOutputTests.swift", "LiveElevenLabsTest.swift", "TaskModelTests.swift", "AsyncTransportTests.swift", "TaskManagerTests.swift", "IntentRouterTests.swift", "ConversationControllerTests.swift", "ClarificationRoutingTests.swift", "ConfirmationRoutingTests.swift", "PermissionRoutingTests.swift", "PhaseFIntegrationTests.swift", "TimeoutWarningTests.swift", "KokoroTests.swift", "ConversationalEngineTests.swift", "SmokeTest.swift"],
            sources: [
                "PhaseG2Tests.swift"
            ]
        )
    ]
)
