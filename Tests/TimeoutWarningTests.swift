import Foundation
import RogerCore

@main
struct TimeoutWarningTestRunner {
    @MainActor
    static func main() async {
        print("=== Roger Phase 2.6 Internal Timeout Classification Hardening Unit Tests ===")
        fflush(stdout)

        testSuccessfulResultWithInternalTimeoutAnnotationClassifiesAsNormalResult()
        testClarificationPromptWithInternalTimeoutAnnotationClassifiesAsClarification()
        testConfirmationPromptWithInternalTimeoutAnnotationClassifiesAsConfirmation()
        testPermissionPromptWithInternalTimeoutAnnotationClassifiesAsPermission()
        testActualTimeoutWithoutUsableResultRemainsTimeoutWarning()
        testTimeoutAnnotationRemovedFromSuccessfulResult()
        testExistingClarificationClassificationUnchanged()
        testExistingConfirmationClassificationUnchanged()
        testExistingPermissionClassificationUnchanged()
        await testTerminalStateExclusivityPreventsLateMutation()
        await testClarificationResumeAfterInternalTimeoutAnnotation()

        print("\n=== ALL PHASE 2.6 TIMEOUT HARDENING TESTS PASSED SUCCESSFULLY! ===")
        fflush(stdout)
    }

    // 1. Successful result with internal timeout annotation
    private static func testSuccessfulResultWithInternalTimeoutAnnotationClassifiesAsNormalResult() {
        print("1. testSuccessfulResultWithInternalTimeoutAnnotationClassifiesAsNormalResult...")
        let rawOutput = "(clarify timed out after 120s — agent will decide)\nCreated folder: /tmp/test"
        let type = InteractionClassifier.classify(rawOutput)

        assert(type == .normalResult, "Expected .normalResult but got \(type)")
        print("   [PASSED]")
        fflush(stdout)
    }

    // 2. Clarification prompt with internal timeout annotation
    private static func testClarificationPromptWithInternalTimeoutAnnotationClassifiesAsClarification() {
        print("2. testClarificationPromptWithInternalTimeoutAnnotationClassifiesAsClarification...")
        let rawOutput = "(clarify timed out after 120s — agent will decide)\nWhich folder would you like me to use?"
        let type = InteractionClassifier.classify(rawOutput)

        if case .clarificationRequested(let prompt) = type {
            assert(prompt == "Which folder would you like me to use?", "Prompt should be cleaned of timeout annotation, got: '\(prompt)'")
            print("   [PASSED]")
        } else {
            fatalError("Expected .clarificationRequested, got \(type)")
        }
        fflush(stdout)
    }

    // 3. Confirmation prompt with internal timeout annotation
    private static func testConfirmationPromptWithInternalTimeoutAnnotationClassifiesAsConfirmation() {
        print("3. testConfirmationPromptWithInternalTimeoutAnnotationClassifiesAsConfirmation...")
        let rawOutput = "(clarify timed out after 120s — agent will decide)\nShould I move the file to Documents?"
        let type = InteractionClassifier.classify(rawOutput)

        if case .confirmationRequested(let prompt) = type {
            assert(prompt == "Should I move the file to Documents?", "Prompt should be cleaned of timeout annotation, got: '\(prompt)'")
            print("   [PASSED]")
        } else {
            fatalError("Expected .confirmationRequested, got \(type)")
        }
        fflush(stdout)
    }

    // 4. Permission prompt with internal timeout annotation
    private static func testPermissionPromptWithInternalTimeoutAnnotationClassifiesAsPermission() {
        print("4. testPermissionPromptWithInternalTimeoutAnnotationClassifiesAsPermission...")
        let rawOutput = "(clarify timed out after 120s — agent will decide)\nPermission is required to access Documents."
        let type = InteractionClassifier.classify(rawOutput)

        if case .permissionRequired(let desc) = type {
            assert(desc == "Permission is required to access Documents.", "Description should be cleaned of timeout annotation, got: '\(desc)'")
            print("   [PASSED]")
        } else {
            fatalError("Expected .permissionRequired, got \(type)")
        }
        fflush(stdout)
    }

    // 5. Actual timeout without usable result remains timeout warning
    private static func testActualTimeoutWithoutUsableResultRemainsTimeoutWarning() {
        print("5. testActualTimeoutWithoutUsableResultRemainsTimeoutWarning...")
        let rawOutput = "Agent timed out after 120 seconds and could not complete the requested task."
        let type = InteractionClassifier.classify(rawOutput)

        if case .completedWithWarning(let warning, let resultText) = type {
            assert(warning == "Completed with a timeout", "Warning matches")
            assert(resultText == rawOutput, "Result text matches raw timeout output")
            print("   [PASSED]")
        } else {
            fatalError("Expected .completedWithWarning, got \(type)")
        }
        fflush(stdout)
    }

    // 6. Timeout annotation removed from successful result
    private static func testTimeoutAnnotationRemovedFromSuccessfulResult() {
        print("6. testTimeoutAnnotationRemovedFromSuccessfulResult...")
        let rawOutput = "(clarify timed out after 120s — agent will decide)\nCreated folder 'Vedant' on Desktop."
        let cleaned = InteractionClassifier.cleanTimeoutText(rawOutput)

        assert(cleaned == "Created folder 'Vedant' on Desktop.", "Technical parenthetical annotation removed, got: '\(cleaned)'")
        assert(!cleaned.contains("timed out"), "Cleaned text does not contain technical annotation")
        print("   [PASSED]")
        fflush(stdout)
    }

    // 7. Existing clarification classification unchanged
    private static func testExistingClarificationClassificationUnchanged() {
        print("7. testExistingClarificationClassificationUnchanged...")
        let rawOutput = "Which folder would you like me to use?"
        let type = InteractionClassifier.classify(rawOutput)

        if case .clarificationRequested(let prompt) = type {
            assert(prompt == "Which folder would you like me to use?", "Prompt matches")
            print("   [PASSED]")
        } else {
            fatalError("Expected .clarificationRequested, got \(type)")
        }
        fflush(stdout)
    }

    // 8. Existing confirmation classification unchanged
    private static func testExistingConfirmationClassificationUnchanged() {
        print("8. testExistingConfirmationClassificationUnchanged...")
        let rawOutput = "Should I proceed with deleting the files?"
        let type = InteractionClassifier.classify(rawOutput)

        if case .confirmationRequested(let prompt) = type {
            assert(prompt == "Should I proceed with deleting the files?", "Prompt matches")
            print("   [PASSED]")
        } else {
            fatalError("Expected .confirmationRequested, got \(type)")
        }
        fflush(stdout)
    }

    // 9. Existing permission classification unchanged
    private static func testExistingPermissionClassificationUnchanged() {
        print("9. testExistingPermissionClassificationUnchanged...")
        let rawOutput = "Operation not permitted"
        let type = InteractionClassifier.classify(rawOutput)

        if case .permissionRequired(let desc) = type {
            assert(desc == "Operation not permitted", "Description matches")
            print("   [PASSED]")
        } else {
            fatalError("Expected .permissionRequired, got \(type)")
        }
        fflush(stdout)
    }

    // 10. Terminal state exclusivity prevents late mutation
    @MainActor
    private static func testTerminalStateExclusivityPreventsLateMutation() async {
        print("10. testTerminalStateExclusivityPreventsLateMutation...")
        let mockScriptPath = "/tmp/mock_hermes_terminal_test.sh"
        let content = """
        #!/bin/sh
        echo "session_id: sess_term_1" >&2
        echo "Task completed successfully"
        """
        try? content.write(toFile: mockScriptPath, atomically: true, encoding: .utf8)
        chmod(mockScriptPath, 0o755)

        let transport = HermesCLITransport(hermesURL: URL(fileURLWithPath: mockScriptPath))
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)

        await manager.startTask(request: "Do task")
        for _ in 0..<20 {
            if manager.activeSnapshot?.state == .completed { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        assert(manager.activeSnapshot?.state == .completed, "Task state is completed (terminal)")

        var lateEventEmitted = false
        manager.onEvent = { _ in lateEventEmitted = true }

        // Attempt cancel on completed task
        await manager.cancelActiveTask()

        assert(manager.activeSnapshot?.state == .completed, "Late cancellation ignored due to terminal-state exclusivity")
        assert(!lateEventEmitted, "No late event emitted after reaching terminal state")

        print("   [PASSED]")
        fflush(stdout)
    }

    // 11. Clarification resume after internal timeout annotation
    @MainActor
    private static func testClarificationResumeAfterInternalTimeoutAnnotation() async {
        print("11. testClarificationResumeAfterInternalTimeoutAnnotation...")
        let mockScriptPath = "/tmp/mock_hermes_clarify_resume.sh"
        let content = """
        #!/bin/sh
        echo "session_id: sess_timeout_resume_99" >&2
        case "$*" in
            *"--resume"*)
                echo "Folder created: Documents"
                ;;
            *)
                echo "(clarify timed out after 120s — agent will decide)"
                echo "Which folder would you like me to use?"
                ;;
        esac
        """
        try? content.write(toFile: mockScriptPath, atomically: true, encoding: .utf8)
        chmod(mockScriptPath, 0o755)

        let transport = HermesCLITransport(hermesURL: URL(fileURLWithPath: mockScriptPath))
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)

        var clarificationEventReceived = false
        var completedEventReceived = false

        manager.onEvent = { event in
            switch event {
            case .clarificationRequested(_, let prompt):
                clarificationEventReceived = true
                assert(prompt == "Which folder would you like me to use?", "Prompt cleaned of internal timeout annotation")
            case .completed(_, let res):
                completedEventReceived = true
                assert(res.contains("Folder created: Documents"), "Resume produced expected result")
            default:
                break
            }
        }

        await manager.startTask(request: "Create folder")
        for _ in 0..<20 {
            if manager.activeSnapshot?.state == .waitingForClarification { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        assert(manager.activeSnapshot?.state == .waitingForClarification, "Task in waitingForClarification state")
        assert(manager.activeSnapshot?.hermesSessionID == "sess_timeout_resume_99", "Hermes session ID preserved")
        assert(clarificationEventReceived, "Clarification event emitted")

        // User answers clarification prompt
        await manager.resumeActiveTask(with: "Documents")
        for _ in 0..<20 {
            if manager.activeSnapshot?.state == .completed { break }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }

        assert(manager.activeSnapshot?.state == .completed, "Task resumed and completed successfully")
        assert(completedEventReceived, "Completed event emitted after resume")
        print("   [PASSED]")
        fflush(stdout)
    }
}
