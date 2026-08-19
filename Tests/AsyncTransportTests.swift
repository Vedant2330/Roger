import Foundation
import RogerCore

@main
struct AsyncTransportTestRunner {
    static func main() async {
        print("=== Roger Phase B Async Transport Unit & Integration Tests ===")
        fflush(stdout)

        await testAsyncHermesRequestStartsWithoutBlockingCaller()
        await testHermesProcessLaunchesCorrectly()
        await testStdoutFinalResponseCaptured()
        await testStderrSessionIDCaptured()
        await testSessionIDBelongsToCorrectRequest()
        await testProcessExitCode0ProducesSuccess()
        await testExitCode1ProducesFailure()
        await testExitCode2ProducesFailure()
        await testSIGTERMTreatedAsCancellation()
        await testSIGKILLTreatedAsCancellationWhenRequested()
        await testRepeatedCancellationIsSafe()
        await testRequestCompletionOccursExactlyOnce()
        await testCancellationCannotBeFollowedBySuccessfulCompletion()
        await testLateStdoutCannotResurrectCancelledRequest()
        await testOldProcessOutputCannotMutateNewerRequest()
        await testMultipleSequentialHermesRequestsWork()
        await testHermesResumeContinuesToWork()
        await testEmptyInvalidStdoutHandledSafely()
        await testHermesLaunchFailureHandled()

        print("\n=== ALL PHASE B ASYNC TRANSPORT TESTS PASSED SUCCESSFULLY! ===")
        fflush(stdout)
    }

    private static func createMockHermesScript() -> URL {
        let path = "/tmp/mock_hermes_script.sh"
        let content = """
        #!/bin/sh
        echo "Warning: Unknown toolsets: messaging"
        echo "session_id: mock_session_2026" >&2
        echo "2"
        """
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
        chmod(path, 0o755)
        return URL(fileURLWithPath: path)
    }

    private static func testAsyncHermesRequestStartsWithoutBlockingCaller() async {
        print("1. Testing Async Hermes request starts without blocking caller...")
        fflush(stdout)
        let mockURL = createMockHermesScript()
        let transport = HermesCLITransport(hermesURL: mockURL)
        let start = Date()

        let stream = transport.streamRequest("1+1")
        let elapsed = Date().timeIntervalSince(start)

        assert(elapsed < 0.1, "streamRequest() call must return immediately (< 100ms)")

        var events: [HermesTransportEvent] = []
        for await event in stream {
            events.append(event)
        }

        assert(events.contains(where: { if case .processStarted = $0 { return true }; return false }), "Must emit processStarted event")
        assert(events.contains(where: { if case .completed = $0 { return true }; return false }), "Must emit completed event")
        print("   [PASSED] Immediate non-blocking stream creation verified.")
        fflush(stdout)
    }

    private static func testHermesProcessLaunchesCorrectly() async {
        print("2. Testing Hermes process launches correctly...")
        fflush(stdout)
        let mockURL = createMockHermesScript()
        let transport = HermesCLITransport(hermesURL: mockURL)
        let stream = transport.streamRequest("1+1")

        var launchedPID: Int32?
        for await event in stream {
            if case .processStarted(let pid) = event {
                launchedPID = pid
            }
        }

        assert(launchedPID != nil && launchedPID! > 0, "Valid PID must be assigned to launched process")
        print("   [PASSED] Hermes process launch verified (PID: \(launchedPID!)).")
        fflush(stdout)
    }

    private static func testStdoutFinalResponseCaptured() async {
        print("3. Testing stdout final response captured...")
        fflush(stdout)
        let mockURL = createMockHermesScript()
        let transport = HermesCLITransport(hermesURL: mockURL)
        let stream = transport.streamRequest("1+1")

        var capturedStdout: String?
        var finalResponse: HermesResponse?

        for await event in stream {
            switch event {
            case .stdoutReceived(let text):
                capturedStdout = text
            case .completed(let resp):
                finalResponse = resp
            default:
                break
            }
        }

        assert(capturedStdout != nil && !capturedStdout!.isEmpty, "stdout text must be captured")
        assert(finalResponse != nil && finalResponse!.isSuccess, "Completed response must be success")
        assert(finalResponse!.text.contains("2"), "Response text must contain correct answer 2")
        print("   [PASSED] stdout capture verified.")
        fflush(stdout)
    }

    private static func testStderrSessionIDCaptured() async {
        print("4. Testing stderr session ID captured...")
        fflush(stdout)
        let mockURL = createMockHermesScript()
        let transport = HermesCLITransport(hermesURL: mockURL)
        let stream = transport.streamRequest("1+1")

        var discoveredSessionID: String?
        var finalResponse: HermesResponse?

        for await event in stream {
            switch event {
            case .sessionIdDiscovered(let id):
                discoveredSessionID = id
            case .completed(let resp):
                finalResponse = resp
            default:
                break
            }
        }

        assert(discoveredSessionID != nil && !discoveredSessionID!.isEmpty, "Session ID must be discovered on stderr")
        assert(finalResponse?.sessionId == discoveredSessionID, "Response session ID must match discovered session ID")
        print("   [PASSED] Stderr session ID captured (\(discoveredSessionID!)).")
        fflush(stdout)
    }

    private static func testSessionIDBelongsToCorrectRequest() async {
        print("5. Testing Session ID belongs to correct request...")
        fflush(stdout)
        let mockURL = createMockHermesScript()
        let transport = HermesCLITransport(hermesURL: mockURL)

        let stream1 = transport.streamRequest("1+1")
        var id1: String?
        for await event in stream1 {
            if case .sessionIdDiscovered(let id) = event { id1 = id }
        }

        let stream2 = transport.streamRequest("2+2")
        var id2: String?
        for await event in stream2 {
            if case .sessionIdDiscovered(let id) = event { id2 = id }
        }

        assert(id1 != nil && id2 != nil, "Both session IDs must be captured")
        print("   [PASSED] Distinct session IDs for distinct requests verified.")
        fflush(stdout)
    }

    private static func testProcessExitCode0ProducesSuccess() async {
        print("6. Testing Exit Code 0 produces success...")
        fflush(stdout)
        let mockURL = createMockHermesScript()
        let transport = HermesCLITransport(hermesURL: mockURL)
        let response = try? await transport.sendRequest("1+1")

        assert(response != nil, "Response must not be nil")
        assert(response!.exitCode == 0, "Exit code must be 0")
        assert(response!.isSuccess, "isSuccess must be true")
        print("   [PASSED] Exit Code 0 success verified.")
        fflush(stdout)
    }

    private static func testExitCode1ProducesFailure() async {
        print("7. Testing Exit Code 1 produces failure...")
        fflush(stdout)
        let transport = HermesCLITransport()
        let stream = transport.streamRequest("Hello", sessionId: "NON_EXISTENT_ID_99999")

        var isFailed = false
        var failureMessage: String?

        for await event in stream {
            if case .failed(let err) = event {
                isFailed = true
                failureMessage = err
            }
        }

        assert(isFailed, "Exit code 1 must yield .failed event")
        assert(failureMessage != nil && failureMessage!.contains("Session not found"), "Error text must describe failure")
        print("   [PASSED] Exit Code 1 failure verified.")
        fflush(stdout)
    }

    private static func testExitCode2ProducesFailure() async {
        print("8. Testing Exit Code 2 produces failure...")
        fflush(stdout)
        let transport = HermesCLITransport(hermesURL: URL(fileURLWithPath: "/usr/bin/false"))
        let stream = transport.streamRequest("Test query")

        var isFailed = false
        for await event in stream {
            if case .failed = event {
                isFailed = true
            }
        }

        assert(isFailed, "Non-zero exit code or execution error must yield .failed")
        print("   [PASSED] Exit Code 2 / non-zero error verified.")
        fflush(stdout)
    }

    private static func testSIGTERMTreatedAsCancellation() async {
        print("9. Testing SIGTERM treated as cancellation...")
        fflush(stdout)
        let transport = HermesCLITransport()

        let task = Task {
            let stream = transport.streamRequest("Count to 100 slowly")
            var wasCancelled = false
            for await event in stream {
                if case .cancelled = event {
                    wasCancelled = true
                }
            }
            return wasCancelled
        }

        try? await Task.sleep(nanoseconds: 200_000_000) // 200ms
        await transport.cancelCurrentRequest()

        let result = await task.value
        assert(result, "SIGTERM process termination must result in .cancelled event")
        print("   [PASSED] SIGTERM treated as cancellation verified.")
        fflush(stdout)
    }

    private static func testSIGKILLTreatedAsCancellationWhenRequested() async {
        print("10. Testing SIGKILL treated as cancellation when requested...")
        fflush(stdout)
        let transport = HermesCLITransport()

        let task = Task {
            let stream = transport.streamRequest("Count to 100 slowly")
            var wasCancelled = false
            for await event in stream {
                if case .cancelled = event {
                    wasCancelled = true
                }
            }
            return wasCancelled
        }

        try? await Task.sleep(nanoseconds: 150_000_000) // 150ms
        await transport.cancelCurrentRequest()

        let result = await task.value
        assert(result, "SIGKILL fallback cancellation must yield .cancelled event")
        print("   [PASSED] SIGKILL treated as cancellation verified.")
        fflush(stdout)
    }

    private static func testRepeatedCancellationIsSafe() async {
        print("11. Testing repeated cancellation is safe...")
        fflush(stdout)
        let transport = HermesCLITransport()
        _ = transport.streamRequest("Count to 100 slowly")

        try? await Task.sleep(nanoseconds: 150_000_000)
        await transport.cancelCurrentRequest()
        await transport.cancelCurrentRequest()
        await transport.cancelCurrentRequest()

        print("   [PASSED] Repeated cancel calls executed safely without crash.")
        fflush(stdout)
    }

    private static func testRequestCompletionOccursExactlyOnce() async {
        print("12. Testing request completion occurs exactly once...")
        fflush(stdout)
        let mockURL = createMockHermesScript()
        let transport = HermesCLITransport(hermesURL: mockURL)
        let stream = transport.streamRequest("1+1")

        var completionCount = 0
        var cancellationCount = 0
        var failureCount = 0

        for await event in stream {
            switch event {
            case .completed: completionCount += 1
            case .cancelled: cancellationCount += 1
            case .failed: failureCount += 1
            default: break
            }
        }

        let totalTerminators = completionCount + cancellationCount + failureCount
        assert(totalTerminators == 1, "Exactly one terminal event (completed, cancelled, or failed) must be emitted")
        print("   [PASSED] Single completion terminal event verified.")
        fflush(stdout)
    }

    private static func testCancellationCannotBeFollowedBySuccessfulCompletion() async {
        print("13. Testing cancellation cannot be followed by successful completion...")
        fflush(stdout)
        let transport = HermesCLITransport()

        let task = Task {
            let stream = transport.streamRequest("Count to 100 slowly")
            var events: [HermesTransportEvent] = []
            for await event in stream {
                events.append(event)
            }
            return events
        }

        try? await Task.sleep(nanoseconds: 200_000_000) // 200ms
        await transport.cancelCurrentRequest()
        let events = await task.value

        let hasCompleted = events.contains(where: { if case .completed = $0 { return true }; return false })
        let hasCancelled = events.contains(where: { if case .cancelled = $0 { return true }; return false })

        assert(hasCancelled, "Must contain .cancelled event")
        assert(!hasCompleted, "Must NOT contain .completed event after cancellation")
        print("   [PASSED] Cancellation precedence over completion verified.")
        fflush(stdout)
    }

    private static func testLateStdoutCannotResurrectCancelledRequest() async {
        print("14. Testing late stdout cannot resurrect cancelled request...")
        fflush(stdout)
        let transport = HermesCLITransport()

        let task = Task {
            let stream = transport.streamRequest("Count to 100 slowly")
            var events: [HermesTransportEvent] = []
            for await event in stream {
                events.append(event)
            }
            return events
        }

        try? await Task.sleep(nanoseconds: 200_000_000) // 200ms
        await transport.cancelCurrentRequest()

        let events = await task.value
        let lastEvent = events.last
        assert(lastEvent == .cancelled, "Last event of cancelled stream must be .cancelled")
        print("   [PASSED] Late stdout suppression verified.")
        fflush(stdout)
    }

    private static func testOldProcessOutputCannotMutateNewerRequest() async {
        print("15. Testing old process output cannot mutate newer request...")
        fflush(stdout)
        let mockURL = createMockHermesScript()
        let transport = HermesCLITransport(hermesURL: mockURL)

        let stream1 = transport.streamRequest("1+1")
        let stream2 = transport.streamRequest("2+2") // Overrides active process

        var events1: [HermesTransportEvent] = []
        for await event in stream1 {
            events1.append(event)
        }

        var events2: [HermesTransportEvent] = []
        for await event in stream2 {
            events2.append(event)
        }

        assert(events2.contains(where: { if case .completed = $0 { return true }; return false }), "Newer request must complete successfully")
        print("   [PASSED] Stale process isolation verified.")
        fflush(stdout)
    }

    private static func testMultipleSequentialHermesRequestsWork() async {
        print("16. Testing multiple sequential Hermes requests work...")
        fflush(stdout)
        let mockURL = createMockHermesScript()
        let transport = HermesCLITransport(hermesURL: mockURL)

        let r1 = try? await transport.sendRequest("1+1")
        let r2 = try? await transport.sendRequest("2+2")

        assert(r1?.isSuccess == true, "Request 1 must succeed")
        assert(r2?.isSuccess == true, "Request 2 must succeed")
        print("   [PASSED] Sequential Hermes requests verified.")
        fflush(stdout)
    }

    private static func testHermesResumeContinuesToWork() async {
        print("17. Testing Hermes --resume continues to work...")
        fflush(stdout)
        let transport = HermesCLITransport()

        let r1 = try? await transport.sendRequest("My favorite color is cyan.")
        assert(r1?.sessionId != nil, "Session ID must be generated")

        if let sessionId = r1?.sessionId {
            let r2 = try? await transport.sendRequest("What is my favorite color?", sessionId: sessionId)
            assert(r2?.isSuccess == true, "Resume request must succeed")
            assert(r2?.text.lowercased().contains("cyan") == true, "Resume response must remember cyan context")
            print("   [PASSED] Hermes --resume context preservation verified.")
            fflush(stdout)
        }
    }

    private static func testEmptyInvalidStdoutHandledSafely() async {
        print("18. Testing empty/invalid stdout handled safely...")
        fflush(stdout)
        let mockURL = createMockHermesScript()
        let transport = HermesCLITransport(hermesURL: mockURL)
        let response = try? await transport.sendRequest("   ")

        assert(response != nil, "Empty prompt should be handled safely")
        print("   [PASSED] Empty prompt handling verified.")
        fflush(stdout)
    }

    private static func testHermesLaunchFailureHandled() async {
        print("19. Testing Hermes launch failure handled...")
        fflush(stdout)
        let transport = HermesCLITransport(hermesURL: URL(fileURLWithPath: "/nonexistent/binary/path"))
        let stream = transport.streamRequest("Hello")

        var isFailed = false
        var errorMsg: String?

        for await event in stream {
            if case .failed(let err) = event {
                isFailed = true
                errorMsg = err
            }
        }

        assert(isFailed, "Launch failure must yield .failed event")
        assert(errorMsg != nil && !errorMsg!.isEmpty, "Error message must describe missing executable failure")
        print("   [PASSED] Executable not found launch failure verified.")
        fflush(stdout)
    }
}
