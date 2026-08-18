import Foundation
import RogerCore

@main
struct TaskModelTestRunner {
    static func main() async {
        print("=== Roger Phase A Task Model Unit Tests ===")

        testTaskSessionCreation()
        testTaskUUIDUniqueness()
        testTaskStateRepresentation()
        testHermesSessionAssociation()
        testTaskSnapshotRepresentation()
        testTaskEventConstruction()
        testCancellationCompletionFailureRepresentation()
        testIdentifierSeparation()

        print("\n=== ALL PHASE A TASK MODEL TESTS PASSED SUCCESSFULLY! ===")
    }

    private static func testTaskSessionCreation() {
        print("1. Testing TaskSession creation...")
        let request = "Organize my screenshots"
        let genID = UUID()
        let session = TaskSession(generationID: genID, originalRequest: request)

        assert(!session.taskID.uuidString.isEmpty, "taskID should be non-empty UUID")
        assert(session.generationID == genID, "generationID should match passed UUID")
        assert(session.state == .idle, "Initial state should be .idle")
        assert(session.originalRequest == request, "originalRequest should match input")
        assert(session.hermesSessionID == nil, "hermesSessionID should be nil initially")
        print("   [PASSED] TaskSession creation verified.")
    }

    private static func testTaskUUIDUniqueness() {
        print("2. Testing TaskUUID uniqueness...")
        let sessions = (0..<100).map { _ in TaskSession(originalRequest: "Query") }
        let uniqueIDs = Set(sessions.map { $0.taskID })
        assert(uniqueIDs.count == 100, "All 100 taskIDs must be unique")
        print("   [PASSED] 100 unique TaskSession taskIDs verified.")
    }

    private static func testTaskStateRepresentation() {
        print("3. Testing TaskState representation...")
        let requiredStates: [TaskState] = [
            .idle,
            .working,
            .waitingForClarification,
            .waitingForConfirmation,
            .waitingForPermission,
            .completed,
            .failed,
            .cancelled
        ]

        assert(requiredStates.count == 8, "Must support all 8 required states")
        assert(!TaskState.idle.isActive && !TaskState.idle.isTerminal, "idle should not be active or terminal")
        assert(TaskState.working.isActive && !TaskState.working.isTerminal, "working should be active")
        assert(TaskState.waitingForClarification.isActive, "waitingForClarification should be active")
        assert(TaskState.waitingForConfirmation.isActive, "waitingForConfirmation should be active")
        assert(TaskState.waitingForPermission.isActive, "waitingForPermission should be active")
        assert(TaskState.completed.isTerminal && !TaskState.completed.isActive, "completed should be terminal")
        assert(TaskState.failed.isTerminal && !TaskState.failed.isActive, "failed should be terminal")
        assert(TaskState.cancelled.isTerminal && !TaskState.cancelled.isActive, "cancelled should be terminal")
        print("   [PASSED] TaskState representation and helpers verified.")
    }

    private static func testHermesSessionAssociation() {
        print("4. Testing Hermes session association...")
        var session = TaskSession(originalRequest: "Test prompt")
        let rogerTaskID = session.taskID
        let hermesID = "20260818_221623_6c650f"

        session.hermesSessionID = hermesID

        assert(session.taskID == rogerTaskID, "Roger taskID must remain unchanged after adding Hermes session ID")
        assert(session.hermesSessionID == hermesID, "Hermes session ID must be associated")
        print("   [PASSED] Hermes session association verified.")
    }

    private static func testTaskSnapshotRepresentation() {
        print("5. Testing TaskSnapshot representation...")
        let startTime = Date().addingTimeInterval(-5.0)
        var session = TaskSession(
            originalRequest: "Analyze codebase",
            state: .working,
            startedAt: startTime,
            activitySummary: "Reading files..."
        )
        session.hermesSessionID = "session_123"

        let snapshot = TaskSnapshot(session: session)

        assert(snapshot.taskID == session.taskID, "Snapshot taskID match")
        assert(snapshot.generationID == session.generationID, "Snapshot generationID match")
        assert(snapshot.hermesSessionID == "session_123", "Snapshot hermesSessionID match")
        assert(snapshot.originalRequest == "Analyze codebase", "Snapshot query match")
        assert(snapshot.state == .working, "Snapshot state match")
        assert(snapshot.activitySummary == "Reading files...", "Snapshot activity match")
        assert(snapshot.elapsedTime >= 4.9, "Snapshot elapsedTime should be >= 5s")
        print("   [PASSED] TaskSnapshot representation verified.")
    }

    private static func testTaskEventConstruction() {
        print("6. Testing TaskEvent construction...")
        let taskID = UUID()
        let events: [TaskEvent] = [
            .taskCreated(taskID: taskID, request: "Run query"),
            .processStarted(taskID: taskID),
            .sessionAssigned(taskID: taskID, hermesSessionID: "sess_01"),
            .outputReceived(taskID: taskID, text: "Output line"),
            .clarificationRequested(taskID: taskID, prompt: "Which file?"),
            .confirmationRequested(taskID: taskID, prompt: "Delete 5 files?"),
            .permissionRequired(taskID: taskID, description: "Full Disk Access"),
            .completed(taskID: taskID, resultText: "Done!"),
            .failed(taskID: taskID, errorText: "Failed"),
            .processExited(taskID: taskID, exitCode: 0),
            .cancelled(taskID: taskID)
        ]

        assert(events.count == 11, "All 11 event cases constructed")
        for event in events {
            assert(event.taskID == taskID, "Each event must expose target taskID")
        }
        print("   [PASSED] TaskEvent construction and target taskID extraction verified.")
    }

    private static func testCancellationCompletionFailureRepresentation() {
        print("7. Testing Cancellation / Completion / Failure representation...")
        var session = TaskSession(originalRequest: "Dangerous action")

        session.state = .cancelled
        assert(session.state.isTerminal, "Cancelled state is terminal")

        session.state = .completed
        session.resultText = "Success response"
        assert(session.resultText == "Success response", "Result text stored")

        session.state = .failed
        session.errorText = "Error details"
        assert(session.errorText == "Error details", "Error text stored")

        print("   [PASSED] Terminal states and representations verified.")
    }

    private static func testIdentifierSeparation() {
        print("8. Testing identifier separation rule...")
        let genID = UUID()
        let session = TaskSession(generationID: genID, originalRequest: "Separate IDs")

        let taskID = session.taskID
        let generationID = session.generationID
        let hermesSessionID = "20260818_221623_6c650f"

        // 1. Task UUID != Generation UUID
        assert(taskID != generationID, "Roger taskID must NOT equal generationID")

        // 2. Task UUID != Hermes Session ID
        assert(taskID.uuidString != hermesSessionID, "Roger taskID string must NOT equal Hermes session ID string")

        // 3. Generation UUID != Hermes Session ID
        assert(generationID.uuidString != hermesSessionID, "Generation UUID string must NOT equal Hermes session ID string")

        print("   [PASSED] Strict 3-way identifier separation rule verified.")
    }
}
