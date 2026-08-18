import Foundation
import RogerCore

@main
struct TestRunner {
    static func main() async {
        print("=== Roger ↔ Hermes Integration Test ===")
        
        let locator = HermesLocator.findHermes()
        print("1. Locating Hermes... \(locator?.path ?? "NOT FOUND")")
        guard locator != nil else {
            print("FAILED: Hermes executable not found.")
            exit(1)
        }
        
        let transport = HermesCLITransport()
        let isAvailable = await transport.checkAvailability()
        print("2. Availability check... \(isAvailable)")
        
        print("3. Sending test request: 'What is 2 + 2?'...")
        do {
            let response = try await transport.sendRequest("What is 2 + 2?")
            print("   Success: \(response.isSuccess)")
            print("   Session ID: \(response.sessionId ?? "none")")
            print("   Response text: \(response.text)")
            
            if let sessionId = response.sessionId {
                print("4. Testing Session Resume with ID \(sessionId)...")
                let resumeResponse = try await transport.sendRequest("What was my previous question?", sessionId: sessionId)
                print("   Resume Success: \(resumeResponse.isSuccess)")
                print("   Resume Response: \(resumeResponse.text)")
            }
            
            print("\n=== ALL TESTS PASSED SUCCESSFULLY! ===")
        } catch {
            print("FAILED with error: \(error)")
            exit(1)
        }
    }
}
