import Foundation

/// Locates the Hermes executable on disk.
public enum HermesLocator {
    private static let home = FileManager.default.homeDirectoryForCurrentUser

    /// Find the Hermes executable using a priority chain.
    public static func findHermes() -> URL? {
        // 1. User-configured path
        if let configured = UserDefaults.standard.string(forKey: "hermesPath"),
           !configured.isEmpty,
           FileManager.default.isExecutableFile(atPath: configured) {
            return URL(fileURLWithPath: configured)
        }

        // 2. Primary location
        let primary = home.appendingPathComponent(".local/bin/hermes")
        if FileManager.default.isExecutableFile(atPath: primary.path) {
            return primary
        }

        // 3. PATH lookup
        if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
            for dir in pathEnv.split(separator: ":") {
                let candidate = URL(fileURLWithPath: String(dir))
                    .appendingPathComponent("hermes")
                if FileManager.default.isExecutableFile(atPath: candidate.path) {
                    return candidate
                }
            }
        }

        // 4. Common fallback paths
        for path in ["/usr/local/bin/hermes", "/opt/homebrew/bin/hermes"] {
            if FileManager.default.isExecutableFile(atPath: path) {
                return URL(fileURLWithPath: path)
            }
        }

        return nil
    }

    public static var isAvailable: Bool {
        findHermes() != nil
    }
}
