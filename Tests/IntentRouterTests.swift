import Foundation
import RogerCore

@main
struct IntentRouterTestRunner {
    static func main() {
        print("=== Roger Phase D IntentRouter Unit Tests ===")

        testStatusQueryRecognition()
        testCancellationRecognition()
        testContinueRecognition()
        testNormalTaskDefaultsToTaskExecution()
        testCaseInsensitiveMatching()
        testWhitespaceHandling()
        testConservativeRouting()
        testEmptyInputHandling()

        print("\n=== ALL INTENTROUTER TESTS PASSED SUCCESSFULLY! ===")
    }

    private static func testStatusQueryRecognition() {
        print("1. Testing status query recognition...")
        let queries = [
            "what's the status?",
            "What's the status",
            "What is the status?",
            "how's that going?",
            "How is it going",
            "Are you still working?",
            "what are you doing?",
            "status"
        ]

        for q in queries {
            let intent = IntentRouter.classify(q)
            assert(intent == .statusQuery, "Query '\(q)' must classify as .statusQuery")
        }
        print("   [PASSED]")
    }

    private static func testCancellationRecognition() {
        print("2. Testing cancellation recognition...")
        let queries = [
            "stop",
            "cancel",
            "stop working",
            "cancel that",
            "never mind",
            "emergency stop"
        ]

        for q in queries {
            let intent = IntentRouter.classify(q)
            assert(intent == .cancelTask, "Query '\(q)' must classify as .cancelTask")
        }
        print("   [PASSED]")
    }

    private static func testContinueRecognition() {
        print("3. Testing continue recognition...")
        let queries = [
            "continue",
            "keep going",
            "carry on"
        ]

        for q in queries {
            let intent = IntentRouter.classify(q)
            assert(intent == .continueTask, "Query '\(q)' must classify as .continueTask")
        }
        print("   [PASSED]")
    }

    private static func testNormalTaskDefaultsToTaskExecution() {
        print("4. Testing normal task defaults to task execution...")
        let query = "Organize my screenshots into folders by month"
        let intent = IntentRouter.classify(query)

        assert(intent == .startTask(query: query), "Normal query must default to .startTask(query)")
        print("   [PASSED]")
    }

    private static func testCaseInsensitiveMatching() {
        print("5. Testing case-insensitive matching...")
        assert(IntentRouter.classify("STOP") == .cancelTask, "Uppercase 'STOP' must classify as .cancelTask")
        assert(IntentRouter.classify("WHAT'S THE STATUS?") == .statusQuery, "Uppercase status query must classify as .statusQuery")
        print("   [PASSED]")
    }

    private static func testWhitespaceHandling() {
        print("6. Testing leading/trailing whitespace handling...")
        let query = "   cancel that   "
        assert(IntentRouter.classify(query) == .cancelTask, "Whitespace-padded query must trim and classify correctly")
        print("   [PASSED]")
    }

    private static func testConservativeRouting() {
        print("7. Testing conservative routing...")
        let query = "Stop by the store and get coffee"
        let intent = IntentRouter.classify(query)
        assert(intent == .startTask(query: query), "Complex prompt starting with 'Stop' must route as .startTask")
        print("   [PASSED]")
    }

    private static func testEmptyInputHandling() {
        print("8. Testing empty input handling...")
        assert(IntentRouter.classify("") == .unknown, "Empty string must classify as .unknown")
        assert(IntentRouter.classify("   ") == .unknown, "Whitespace-only string must classify as .unknown")
        print("   [PASSED]")
    }
}
