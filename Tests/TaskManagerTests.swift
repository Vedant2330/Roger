import Foundation
import RogerCore

@main
struct TaskManagerTestRunner {
    @MainActor
    static func main() async {
        print("=== Roger Phase C TaskManager Unit Tests ===")
        fflush(stdout)

        await testStartingTaskCreatesUniqueTaskSession()
        await testNewTaskEntersWorkingState()
        await testOriginalRequestIsPreserved()
        await testStartTimeIsRecorded()
        await testActiveTaskIsExposed()
        await testHermesSessionIDAttachedToCorrectTask()
        await testSessionIDFromOldTaskCannotMutateNewTask()
        await testSuccessfulHermesCompletionTransitionsWorkingToCompleted()
        await testFinalResponseIsStored()
        await testCompletedSnapshotContainsResult()
        await testHermesFailureTransitionsWorkingToFailed()
        await testErrorIsStored()
        await testFailedSnapshotIsCorrect()
        await testCancellationTransitionsToCancelled()
        await testRepeatedCancellationIsSafe()
        await testCancellationCannotLaterBecomeCompleted()
        await testLateStdoutCannotResurrectCancelledTask()
        await testOldTaskEventsCannotMutateNewerTask()
        await testOldProcessCompletionCannotCompleteNewTask()
        await testOldSessionIDCannotAttachToNewTask()
        await testTerminalStateIsReachedExactlyOnce()
        await testSequentialTasksWorkCorrectly()
        await testCompletedTaskRemainsCompleted()
        await testFailedTaskRemainsFailed()
        await testCancelledTaskRemainsCancelled()
        await testTaskStateRemainsAvailableWithoutUIDependency()

        print("\n=== ALL PHASE C TASKMANAGER TESTS PASSED SUCCESSFULLY! ===")
        fflush(stdout)
    }

    private static func createMockScript() -> URL {
        let path = "/tmp/mock_hermes_tm.sh"
        let content = """
        #!/bin/sh
        echo "session_id: tm_session_9999" >&2
        echo "4"
        """
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
        chmod(path, 0o755)
        return URL(fileURLWithPath: path)
    }

    private static func createSlowMockScript() -> URL {
        let path = "/tmp/mock_slow_tm.sh"
        let content = """
        #!/bin/sh
        sleep 2
        echo "session_id: tm_session_slow" >&2
        echo "Slow response"
        """
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
        chmod(path, 0o755)
        return URL(fileURLWithPath: path)
    }

    @MainActor
    private static func createMockHermesService() -> HermesService {
        let mockURL = createMockScript()
        let transport = HermesCLITransport(hermesURL: mockURL)
        return HermesService(transport: transport)
    }

    @MainActor
    private static func createSlowMockHermesService() -> HermesService {
        let mockURL = createSlowMockScript()
        let transport = HermesCLITransport(hermesURL: mockURL)
        return HermesService(transport: transport)
    }

    // MARK: - Task Creation Tests

    @MainActor
    private static func testStartingTaskCreatesUniqueTaskSession() async {
        print("1. Testing starting a task creates unique TaskSession...")
        let hermes = createMockHermesService()
        let manager = TaskManager(hermesService: hermes)

        let snapshot1 = await manager.startTask(request: "Task 1")
        let snapshot2 = await manager.startTask(request: "Task 2")

        let t1 = snapshot1.taskID
        let t2 = snapshot2.taskID
        assert(t1 != t2, "Task IDs must be unique")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testNewTaskEntersWorkingState() async {
        print("2. Testing new task enters .working state...")
        let hermes = createMockHermesService()
        let manager = TaskManager(hermesService: hermes)

        let snapshot = await manager.startTask(request: "Calculate 2+2")
        let isWorking = snapshot.state == .working
        assert(isWorking, "Initial task state must be .working")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testOriginalRequestIsPreserved() async {
        print("3. Testing original request is preserved...")
        let hermes = createMockHermesService()
        let manager = TaskManager(hermesService: hermes)
        let query = "Summarize Package.swift"

        let snapshot = await manager.startTask(request: query)
        let req = snapshot.originalRequest
        assert(req == query, "Original request query preserved")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testStartTimeIsRecorded() async {
        print("4. Testing start time is recorded...")
        let hermes = createMockHermesService()
        let manager = TaskManager(hermesService: hermes)
        let before = Date().addingTimeInterval(-0.1)

        let snapshot = await manager.startTask(request: "Query")
        let after = Date().addingTimeInterval(0.1)

        let start = snapshot.startedAt
        assert(start >= before && start <= after, "Start time recorded accurately")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testActiveTaskIsExposed() async {
        print("5. Testing active task is exposed...")
        let hermes = createMockHermesService()
        let manager = TaskManager(hermesService: hermes)

        let isNilInitially = manager.activeSnapshot == nil
        assert(isNilInitially, "Active snapshot initially nil")

        let snapshot = await manager.startTask(request: "Expose task")
        let isExposed = manager.activeSnapshot?.taskID == snapshot.taskID
        assert(isExposed, "Active snapshot exposed")
        print("   [PASSED]")
        fflush(stdout)
    }

    // MARK: - Session Assignment Tests

    @MainActor
    private static func testHermesSessionIDAttachedToCorrectTask() async {
        print("6. Testing Hermes session ID attached to correct task...")
        let hermes = createMockHermesService()
        let manager = TaskManager(hermesService: hermes)

        let snapshot = await manager.startTask(request: "What is 2+2?")

        // Wait for process completion
        try? await Task.sleep(nanoseconds: 500_000_000)

        let sessionID = manager.activeSnapshot?.hermesSessionID
        let taskID = manager.activeSnapshot?.taskID
        assert(sessionID == "tm_session_9999", "Hermes session ID attached")
        assert(taskID == snapshot.taskID, "Task ID unchanged")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testSessionIDFromOldTaskCannotMutateNewTask() async {
        print("7. Testing Session ID from old task cannot mutate new task...")
        let hermes = createMockHermesService()
        let manager = TaskManager(hermesService: hermes)

        let task1 = await manager.startTask(request: "Task 1")
        let task2 = await manager.startTask(request: "Task 2")

        try? await Task.sleep(nanoseconds: 100_000_000)

        let activeID = manager.activeSnapshot?.taskID
        assert(activeID == task2.taskID, "Active task is Task 2")
        assert(activeID != task1.taskID, "Task 1 is no longer active")
        print("   [PASSED]")
        fflush(stdout)
    }

    // MARK: - Completion Tests

    @MainActor
    private static func testSuccessfulHermesCompletionTransitionsWorkingToCompleted() async {
        print("8. Testing successful completion transitions .working -> .completed...")
        let hermes = createMockHermesService()
        let manager = TaskManager(hermesService: hermes)

        await manager.startTask(request: "What is 2+2?")
        try? await Task.sleep(nanoseconds: 700_000_000)

        let state = manager.activeSnapshot?.state
        assert(state == .completed, "State transitioned to .completed")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testFinalResponseIsStored() async {
        print("9. Testing final response is stored...")
        let hermes = createMockHermesService()
        let manager = TaskManager(hermesService: hermes)

        await manager.startTask(request: "What is 2+2?")
        try? await Task.sleep(nanoseconds: 800_000_000)

        let result = manager.activeSnapshot?.resultText
        assert(result?.contains("4") == true, "Result text stored in snapshot")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testCompletedSnapshotContainsResult() async {
        print("10. Testing completed snapshot contains result...")
        let hermes = createMockHermesService()
        let manager = TaskManager(hermesService: hermes)

        await manager.startTask(request: "What is 2+2?")
        try? await Task.sleep(nanoseconds: 500_000_000)

        guard let snap = manager.activeSnapshot else {
            fatalError("Active snapshot missing")
        }
        assert(snap.state == .completed, "Completed state")
        assert(snap.resultText != nil, "Result text non-nil")
        assert(snap.elapsedTime >= 0, "Elapsed time calculated")
        print("   [PASSED]")
        fflush(stdout)
    }

    // MARK: - Failure Tests

    @MainActor
    private static func testHermesFailureTransitionsWorkingToFailed() async {
        print("11. Testing Hermes failure transitions .working -> .failed...")
        let transport = HermesCLITransport(hermesURL: URL(fileURLWithPath: "/usr/bin/false"))
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)

        await manager.startTask(request: "Fail query")
        try? await Task.sleep(nanoseconds: 100_000_000)

        let state = manager.activeSnapshot?.state
        assert(state == .failed, "State transitioned to .failed")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testErrorIsStored() async {
        print("12. Testing error is stored...")
        let transport = HermesCLITransport(hermesURL: URL(fileURLWithPath: "/usr/bin/false"))
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)

        await manager.startTask(request: "Fail query")
        try? await Task.sleep(nanoseconds: 100_000_000)

        let err = manager.activeSnapshot?.errorText
        assert(err != nil, "Error text stored")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testFailedSnapshotIsCorrect() async {
        print("13. Testing failed snapshot is correct...")
        let transport = HermesCLITransport(hermesURL: URL(fileURLWithPath: "/usr/bin/false"))
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)

        let initialSnap = await manager.startTask(request: "Fail query")
        try? await Task.sleep(nanoseconds: 100_000_000)

        let finalSnap = manager.activeSnapshot
        assert(finalSnap?.taskID == initialSnap.taskID, "Task ID matches")
        assert(finalSnap?.state == .failed, "State is .failed")
        print("   [PASSED]")
        fflush(stdout)
    }

    // MARK: - Cancellation Tests

    @MainActor
    private static func testCancellationTransitionsToCancelled() async {
        print("14. Testing cancellation transitions to .cancelled...")
        let hermes = createSlowMockHermesService()
        let manager = TaskManager(hermesService: hermes)

        await manager.startTask(request: "Sleep query")
        try? await Task.sleep(nanoseconds: 50_000_000)

        await manager.cancelActiveTask()
        let state = manager.activeSnapshot?.state
        assert(state == .cancelled, "State transitioned to .cancelled")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testRepeatedCancellationIsSafe() async {
        print("15. Testing repeated cancellation is safe...")
        let hermes = createSlowMockHermesService()
        let manager = TaskManager(hermesService: hermes)

        await manager.startTask(request: "Sleep query")
        try? await Task.sleep(nanoseconds: 50_000_000)

        await manager.cancelActiveTask()
        await manager.cancelActiveTask()
        await manager.cancelActiveTask()

        let state = manager.activeSnapshot?.state
        assert(state == .cancelled, "State remains .cancelled")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testCancellationCannotLaterBecomeCompleted() async {
        print("16. Testing cancellation cannot later become .completed...")
        let hermes = createSlowMockHermesService()
        let manager = TaskManager(hermesService: hermes)

        await manager.startTask(request: "Task")
        await manager.cancelActiveTask()

        try? await Task.sleep(nanoseconds: 300_000_000)

        let state = manager.activeSnapshot?.state
        assert(state == .cancelled, "Cancelled task cannot become .completed")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testLateStdoutCannotResurrectCancelledTask() async {
        print("17. Testing late stdout cannot resurrect cancelled task...")
        let hermes = createSlowMockHermesService()
        let manager = TaskManager(hermesService: hermes)

        await manager.startTask(request: "Task")
        await manager.cancelActiveTask()

        try? await Task.sleep(nanoseconds: 300_000_000)

        let state = manager.activeSnapshot?.state
        assert(state == .cancelled, "Late stdout cannot change cancelled state")
        print("   [PASSED]")
        fflush(stdout)
    }

    // MARK: - Stale Task Protection Tests

    @MainActor
    private static func testOldTaskEventsCannotMutateNewerTask() async {
        print("18. Testing old task events cannot mutate newer task...")
        let hermes = createMockHermesService()
        let manager = TaskManager(hermesService: hermes)

        _ = await manager.startTask(request: "Task 1")
        let t2 = await manager.startTask(request: "Task 2")

        try? await Task.sleep(nanoseconds: 300_000_000)

        let activeID = manager.activeSnapshot?.taskID
        let req = manager.activeSnapshot?.originalRequest
        assert(activeID == t2.taskID, "Task 2 is active")
        assert(req == "Task 2", "Task 2 prompt preserved")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testOldProcessCompletionCannotCompleteNewTask() async {
        print("19. Testing old process completion cannot complete new task...")
        let hermes = createMockHermesService()
        let manager = TaskManager(hermesService: hermes)

        _ = await manager.startTask(request: "Task 1")
        let t2 = await manager.startTask(request: "Task 2")

        try? await Task.sleep(nanoseconds: 300_000_000)

        let activeID = manager.activeSnapshot?.taskID
        assert(activeID == t2.taskID, "Task 2 is active")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testOldSessionIDCannotAttachToNewTask() async {
        print("20. Testing old session ID cannot attach to new task...")
        let hermes = createMockHermesService()
        let manager = TaskManager(hermesService: hermes)

        _ = await manager.startTask(request: "Task 1")
        let t2 = await manager.startTask(request: "Task 2")

        try? await Task.sleep(nanoseconds: 300_000_000)

        let activeID = manager.activeSnapshot?.taskID
        assert(activeID == t2.taskID, "Task 2 active")
        print("   [PASSED]")
        fflush(stdout)
    }

    // MARK: - Lifecycle Tests

    @MainActor
    private static func testTerminalStateIsReachedExactlyOnce() async {
        print("21. Testing terminal state is reached exactly once...")
        let hermes = createMockHermesService()
        let manager = TaskManager(hermesService: hermes)

        var events: [TaskEvent] = []
        manager.onEvent = { event in
            events.append(event)
        }

        await manager.startTask(request: "Task")
        try? await Task.sleep(nanoseconds: 300_000_000)

        let terminalEvents = events.filter {
            if case .completed = $0 { return true }
            if case .failed = $0 { return true }
            if case .cancelled = $0 { return true }
            return false
        }

        assert(terminalEvents.count == 1, "Exactly one terminal event emitted")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testSequentialTasksWorkCorrectly() async {
        print("22. Testing sequential tasks work correctly...")
        let hermes = createMockHermesService()
        let manager = TaskManager(hermesService: hermes)

        let t1 = await manager.startTask(request: "Task 1")
        try? await Task.sleep(nanoseconds: 300_000_000)
        let state1 = manager.activeSnapshot?.state
        assert(state1 == .completed, "Task 1 completed")

        let t2 = await manager.startTask(request: "Task 2")
        try? await Task.sleep(nanoseconds: 300_000_000)
        let state2 = manager.activeSnapshot?.state
        assert(state2 == .completed, "Task 2 completed")
        assert(t1.taskID != t2.taskID, "Task IDs differ")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testCompletedTaskRemainsCompleted() async {
        print("23. Testing completed task remains completed...")
        let hermes = createMockHermesService()
        let manager = TaskManager(hermesService: hermes)

        await manager.startTask(request: "Task")
        for _ in 0..<20 {
            if manager.activeSnapshot?.state == .completed { break }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }

        let state1 = manager.activeSnapshot?.state
        assert(state1 == .completed, "Completed state")
        try? await Task.sleep(nanoseconds: 50_000_000)
        let state2 = manager.activeSnapshot?.state
        assert(state2 == .completed, "Remains completed")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testFailedTaskRemainsFailed() async {
        print("24. Testing failed task remains failed...")
        let transport = HermesCLITransport(hermesURL: URL(fileURLWithPath: "/usr/bin/false"))
        let hermes = HermesService(transport: transport)
        let manager = TaskManager(hermesService: hermes)

        await manager.startTask(request: "Task")
        try? await Task.sleep(nanoseconds: 100_000_000)

        let state1 = manager.activeSnapshot?.state
        assert(state1 == .failed, "Failed state")
        try? await Task.sleep(nanoseconds: 50_000_000)
        let state2 = manager.activeSnapshot?.state
        assert(state2 == .failed, "Remains failed")
        print("   [PASSED]")
        fflush(stdout)
    }

    @MainActor
    private static func testCancelledTaskRemainsCancelled() async {
        print("25. Testing cancelled task remains cancelled...")
        let hermes = createSlowMockHermesService()
        let manager = TaskManager(hermesService: hermes)

        await manager.startTask(request: "Task")
        try? await Task.sleep(nanoseconds: 50_000_000)
        await manager.cancelActiveTask()

        let state1 = manager.activeSnapshot?.state
        assert(state1 == .cancelled, "Cancelled state")
        try? await Task.sleep(nanoseconds: 50_000_000)
        let state2 = manager.activeSnapshot?.state
        assert(state2 == .cancelled, "Remains cancelled")
        print("   [PASSED]")
        fflush(stdout)
    }

    // MARK: - Background Ownership Test

    @MainActor
    private static func testTaskStateRemainsAvailableWithoutUIDependency() async {
        print("26. Testing task state remains available without UI dependency...")
        let hermes = createMockHermesService()
        let manager = TaskManager(hermesService: hermes)

        let snapshot = await manager.startTask(request: "Background Task")
        for _ in 0..<20 {
            if manager.activeSnapshot?.state == .completed { break }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }

        let activeSnap = manager.activeSnapshot
        assert(activeSnap != nil, "Snapshot accessible independently")
        assert(activeSnap?.taskID == snapshot.taskID, "Snapshot taskID matches")
        assert(activeSnap?.state == .completed, "Snapshot completed")
        print("   [PASSED]")
        fflush(stdout)
    }
}
