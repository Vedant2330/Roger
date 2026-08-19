import Foundation
import RogerCore

@main
struct TimeoutWarningTestRunner {
    @MainActor
    static func main() async {
        print("=== Roger Phase F.1c Timeout Warning Unit Tests ===")
        fflush(stdout)

        testTimeoutWarningClassification()
        testCleanTimeoutText()
        await testTaskManagerCompletedWithWarningState()

        print("\n=== ALL TIMEOUT WARNING TESTS PASSED SUCCESSFULLY! ===")
        fflush(stdout)
    }

    private static func testTimeoutWarningClassification() {
        print("1. Testing timeout warning classification...")
        let rawOutput = "(clarify timed out after 120s — agent will decide)\nCreated folder: /tmp/test"
        let type = InteractionClassifier.classify(rawOutput)

        if case .completedWithWarning(let warn, let res) = type {
            assert(warn == "Completed with a timeout", "Warning string matches")
            assert(!res.contains("timed out"), "Result text cleaned of parenthetical technical text")
            print("   [PASSED]")
        } else {
            fatalError("Failed to classify timeout warning")
        }
        fflush(stdout)
    }

    private static func testCleanTimeoutText() {
        print("2. Testing cleanTimeoutText regex stripping...")
        let raw = "(clarify timed out after 120s — agent will decide)\nCreated folder"
        let cleaned = InteractionClassifier.cleanTimeoutText(raw)

        assert(cleaned == "Created folder", "Technical parenthetical annotation stripped")
        print("   [PASSED]")
        fflush(stdout)
    }

    private static func createMockTimeoutScript() -> URL {
        let path = "/tmp/mock_hermes_timeout.sh"
        let content = """
        #!/bin/sh
        echo "session_id: sess_to_100" >&2
        echo "(clarify timed out after 120s — agent will decide)"
        echo "Created folder: /tmp/myfolder"
        """
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
        chmod(path, 0o755)
        return URL(fileURLWithPath: path)
    }

    @MainActor
    private static func testTaskManagerCompletedWithWarningState() async {
        print("3. Testing TaskManager completedWithWarning state...")
        let mockURL = createMockTimeoutScript()
        let transport = HermesCLITransport(hermesURL: mockURL)
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)

        var warningEventEmitted = false
        manager.onEvent = { event in
            if case .completedWithWarning = event {
                warningEventEmitted = true
            }
        }

        await manager.startTask(request: "Create folder")
        for _ in 0..<20 {
            if manager.activeSnapshot?.state == .completed { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        let snap = manager.activeSnapshot
        assert(snap?.state == .completed, "State is .completed")
        assert(snap?.warningDescription == "Completed with a timeout", "Warning description populated")
        assert(warningEventEmitted, "completedWithWarning event emitted")
        print("   [PASSED]")
        fflush(stdout)
    }
}
