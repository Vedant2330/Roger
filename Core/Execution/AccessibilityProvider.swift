import Foundation
import ApplicationServices
import AppKit

// MARK: - Element Reference & Attributes

public final class AccessibilityElementRef: @unchecked Sendable {
    public let rawElement: AXUIElement?
    public let mockID: String?

    public init(rawElement: AXUIElement) {
        self.rawElement = rawElement
        self.mockID = nil
    }

    public init(mockID: String) {
        self.rawElement = nil
        self.mockID = mockID
    }
}

public struct AccessibilityElementAttributes: Sendable {
    public let role: String?
    public let title: String?
    public let value: String?
    public let descriptionText: String?
    public let identifier: String?
    public let bounds: CGRect?
    public let enabled: Bool
    public let focused: Bool
    public let selected: Bool

    public init(
        role: String? = nil,
        title: String? = nil,
        value: String? = nil,
        descriptionText: String? = nil,
        identifier: String? = nil,
        bounds: CGRect? = nil,
        enabled: Bool = true,
        focused: Bool = false,
        selected: Bool = false
    ) {
        self.role = role
        self.title = title
        self.value = value
        self.descriptionText = descriptionText
        self.identifier = identifier
        self.bounds = bounds
        self.enabled = enabled
        self.focused = focused
        self.selected = selected
    }
}

// MARK: - Backend Protocol

public protocol AccessibilityBackendProtocol: Sendable {
    func isProcessTrusted() -> Bool
    func frontmostApplicationPID() -> pid_t?
    func pidForBundleIdentifier(_ bundleID: String) -> pid_t?
    func rootElement(for pid: pid_t) -> AccessibilityElementRef?
    func copyChildren(of element: AccessibilityElementRef) -> [AccessibilityElementRef]
    func copyAttributes(of element: AccessibilityElementRef) -> AccessibilityElementAttributes?
    func performPressAction(on element: AccessibilityElementRef) -> Bool
}

// MARK: - Real Accessibility Backend

public final class RealAccessibilityBackend: AccessibilityBackendProtocol, @unchecked Sendable {
    public init() {}

    public func isProcessTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    public func frontmostApplicationPID() -> pid_t? {
        NSWorkspace.shared.frontmostApplication?.processIdentifier
    }

    public func pidForBundleIdentifier(_ bundleID: String) -> pid_t? {
        NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleID })?.processIdentifier
    }

    public func rootElement(for pid: pid_t) -> AccessibilityElementRef? {
        AccessibilityElementRef(rawElement: AXUIElementCreateApplication(pid))
    }

    public func copyChildren(of element: AccessibilityElementRef) -> [AccessibilityElementRef] {
        guard let ax = element.rawElement else { return [] }
        var value: CFTypeRef?

        var err = AXUIElementCopyAttributeValue(ax, kAXWindowsAttribute as CFString, &value)
        if err != .success || value == nil {
            err = AXUIElementCopyAttributeValue(ax, kAXChildrenAttribute as CFString, &value)
        }

        guard err == .success, let array = value as? [AXUIElement] else { return [] }
        return array.map { AccessibilityElementRef(rawElement: $0) }
    }

    public func copyAttributes(of element: AccessibilityElementRef) -> AccessibilityElementAttributes? {
        guard let ax = element.rawElement else { return nil }

        func copyString(_ attr: String) -> String? {
            var value: CFTypeRef?
            let err = AXUIElementCopyAttributeValue(ax, attr as CFString, &value)
            guard err == .success, let val = value else { return nil }
            return val as? String
        }

        func copyBool(_ attr: String) -> Bool {
            var value: CFTypeRef?
            let err = AXUIElementCopyAttributeValue(ax, attr as CFString, &value)
            guard err == .success, let val = value as? NSNumber else { return false }
            return val.boolValue
        }

        func copyBounds() -> CGRect? {
            var posVal: CFTypeRef?
            var sizeVal: CFTypeRef?
            let errPos = AXUIElementCopyAttributeValue(ax, kAXPositionAttribute as CFString, &posVal)
            let errSize = AXUIElementCopyAttributeValue(ax, kAXSizeAttribute as CFString, &sizeVal)

            guard errPos == .success, errSize == .success,
                  let pos = posVal, let sz = sizeVal else { return nil }

            var point = CGPoint.zero
            var size = CGSize.zero
            let gotPoint = AXValueGetValue(pos as! AXValue, .cgPoint, &point)
            let gotSize = AXValueGetValue(sz as! AXValue, .cgSize, &size)

            guard gotPoint, gotSize else { return nil }
            return CGRect(origin: point, size: size)
        }

        let role = copyString(kAXRoleAttribute as String)
        let title = copyString(kAXTitleAttribute as String)
        let valStr = copyString(kAXValueAttribute as String)
        let desc = copyString(kAXDescriptionAttribute as String)
        let identifier = copyString(kAXIdentifierAttribute as String)
        let bounds = copyBounds()
        let enabled = copyBool(kAXEnabledAttribute as String)
        let focused = copyBool(kAXFocusedAttribute as String)
        let selected = copyBool(kAXSelectedAttribute as String)

        return AccessibilityElementAttributes(
            role: role,
            title: title,
            value: valStr,
            descriptionText: desc,
            identifier: identifier,
            bounds: bounds,
            enabled: enabled,
            focused: focused,
            selected: selected
        )
    }

    public func performPressAction(on element: AccessibilityElementRef) -> Bool {
        guard let ax = element.rawElement else { return false }
        let err = AXUIElementPerformAction(ax, kAXPressAction as CFString)
        return err == .success
    }
}

// MARK: - Accessibility Provider Protocol

public protocol AccessibilityProviderProtocol: Sendable {
    func isPermissionGranted() -> Bool

    func findTarget(
        label: String,
        role: String?,
        appBundleID: String?,
        maxDepth: Int?
    ) async -> TargetCandidate?

    func findTargets(
        label: String,
        role: String?,
        appBundleID: String?,
        maxDepth: Int?
    ) async -> [TargetCandidate]

    func performPress(candidate: TargetCandidate) async -> Bool
}

public extension AccessibilityProviderProtocol {
    func findTarget(
        label: String,
        role: String? = nil,
        appBundleID: String? = nil,
        maxDepth: Int? = nil
    ) async -> TargetCandidate? {
        await findTarget(label: label, role: role, appBundleID: appBundleID, maxDepth: maxDepth)
    }

    func findTargets(
        label: String,
        role: String? = nil,
        appBundleID: String? = nil,
        maxDepth: Int? = nil
    ) async -> [TargetCandidate] {
        await findTargets(label: label, role: role, appBundleID: appBundleID, maxDepth: maxDepth)
    }
}

// MARK: - Accessibility Provider Implementation

public final class AccessibilityProvider: AccessibilityProviderProtocol, @unchecked Sendable {
    private let backend: AccessibilityBackendProtocol
    private let lock = NSLock()
    private var elementCache: [UUID: AccessibilityElementRef] = [:]
    public let timeoutSeconds: Double

    public init(
        backend: AccessibilityBackendProtocol = RealAccessibilityBackend(),
        timeoutSeconds: Double = 0.5
    ) {
        self.backend = backend
        self.timeoutSeconds = timeoutSeconds
    }

    public func isPermissionGranted() -> Bool {
        backend.isProcessTrusted()
    }

    public func findTarget(
        label: String,
        role: String? = nil,
        appBundleID: String? = nil,
        maxDepth: Int? = nil
    ) async -> TargetCandidate? {
        let results = await findTargets(label: label, role: role, appBundleID: appBundleID, maxDepth: maxDepth)
        return results.first
    }

    public func findTargets(
        label: String,
        role: String? = nil,
        appBundleID: String? = nil,
        maxDepth: Int? = nil
    ) async -> [TargetCandidate] {
        guard isPermissionGranted() else { return [] }

        let effectiveMaxDepth = maxDepth ?? 10

        do {
            return try await executeWithTimeout(seconds: timeoutSeconds) { [weak self] in
                guard let self = self else { return [] }
                return self.performTargetedSearch(
                    label: label,
                    roleFilter: role,
                    appBundleID: appBundleID,
                    maxDepth: effectiveMaxDepth
                )
            }
        } catch {
            return []
        }
    }

    public func performPress(candidate: TargetCandidate) async -> Bool {
        guard isPermissionGranted() else { return false }

        do {
            return try await executeWithTimeout(seconds: timeoutSeconds) { [weak self] in
                guard let self = self else { return false }
                guard let element = self.getCachedElement(for: candidate.id) else {
                    return false
                }
                return self.backend.performPressAction(on: element)
            }
        } catch {
            return false
        }
    }

    // MARK: - Cache Helpers

    private func cacheElement(_ element: AccessibilityElementRef, for id: UUID) {
        lock.lock()
        defer { lock.unlock() }
        elementCache[id] = element
    }

    private func getCachedElement(for id: UUID) -> AccessibilityElementRef? {
        lock.lock()
        defer { lock.unlock() }
        return elementCache[id]
    }

    // MARK: - Search Traversal

    private func performTargetedSearch(
        label: String,
        roleFilter: String?,
        appBundleID: String?,
        maxDepth: Int
    ) -> [TargetCandidate] {
        let pid: pid_t?
        if let bundleID = appBundleID {
            pid = backend.pidForBundleIdentifier(bundleID)
        } else {
            pid = backend.frontmostApplicationPID()
        }

        guard let targetPID = pid, let root = backend.rootElement(for: targetPID) else {
            return []
        }

        var results: [TargetCandidate] = []
        var visitedCount = 0

        func dfs(element: AccessibilityElementRef, currentDepth: Int) {
            guard currentDepth <= maxDepth else { return }
            visitedCount += 1

            if let attrs = backend.copyAttributes(of: element) {
                if let candidate = self.evaluateMatch(
                    attrs: attrs,
                    searchLabel: label,
                    roleFilter: roleFilter,
                    appBundleID: appBundleID,
                    pid: targetPID
                ) {
                    self.cacheElement(element, for: candidate.id)
                    results.append(candidate)
                }
            }

            let children = backend.copyChildren(of: element)
            for child in children {
                dfs(element: child, currentDepth: currentDepth + 1)
            }
        }

        dfs(element: root, currentDepth: 0)

        // Sort by confidence descending
        return results.sorted(by: { $0.confidence > $1.confidence })
    }

    private func evaluateMatch(
        attrs: AccessibilityElementAttributes,
        searchLabel: String,
        roleFilter: String?,
        appBundleID: String?,
        pid: pid_t
    ) -> TargetCandidate? {
        // Role check
        if let requiredRole = roleFilter {
            guard let elementRole = attrs.role,
                  elementRole.caseInsensitiveCompare(requiredRole) == .orderedSame ||
                  elementRole.localizedCaseInsensitiveContains(requiredRole) else {
                return nil
            }
        }

        let cleanSearch = searchLabel.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleanSearch.isEmpty else { return nil }

        let title = attrs.title ?? ""
        let desc = attrs.descriptionText ?? ""
        let val = attrs.value ?? ""
        let ident = attrs.identifier ?? ""

        var confidence: Float = 0.0

        if title.lowercased() == cleanSearch {
            confidence = 1.0
        } else if title.localizedCaseInsensitiveContains(cleanSearch) {
            confidence = 0.95
        } else if desc.lowercased() == cleanSearch {
            confidence = 0.90
        } else if desc.localizedCaseInsensitiveContains(cleanSearch) {
            confidence = 0.85
        } else if val.lowercased() == cleanSearch || val.localizedCaseInsensitiveContains(cleanSearch) {
            confidence = 0.80
        } else if ident.lowercased() == cleanSearch || ident.localizedCaseInsensitiveContains(cleanSearch) {
            confidence = 0.75
        }

        guard confidence > 0.0 else { return nil }

        let bounds = attrs.bounds ?? .zero

        return TargetCandidate(
            role: attrs.role ?? "AXUnknown",
            title: title.isEmpty ? (desc.isEmpty ? (ident.isEmpty ? searchLabel : ident) : desc) : title,
            value: attrs.value,
            descriptionText: attrs.descriptionText,
            identifier: attrs.identifier,
            bounds: bounds,
            confidence: confidence,
            appBundleID: appBundleID,
            pid: pid,
            enabled: attrs.enabled,
            focused: attrs.focused,
            selected: attrs.selected
        )
    }

    // MARK: - Concurrency Timeout Helper

    private enum TimeoutError: Error {
        case timedOut
    }

    private final class ThreadSafeFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var flag = false

        func setIfFalse() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if !flag {
                flag = true
                return true
            }
            return false
        }
    }

    private func executeWithTimeout<T: Sendable>(
        seconds: Double,
        operation: @Sendable @escaping () async throws -> T
    ) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            let flag = ThreadSafeFlag()

            var workTask: Task<Void, Never>?
            var timeoutTask: Task<Void, Never>?

            workTask = Task.detached(priority: .userInitiated) {
                do {
                    let result = try await operation()
                    if flag.setIfFalse() {
                        timeoutTask?.cancel()
                        continuation.resume(returning: result)
                    }
                } catch {
                    if flag.setIfFalse() {
                        timeoutTask?.cancel()
                        continuation.resume(throwing: error)
                    }
                }
            }

            timeoutTask = Task.detached(priority: .userInitiated) {
                let nanoseconds = UInt64(seconds * 1_000_000_000)
                try? await Task.sleep(nanoseconds: nanoseconds)
                if flag.setIfFalse() {
                    workTask?.cancel()
                    continuation.resume(throwing: TimeoutError.timedOut)
                }
            }
        }
    }
}
