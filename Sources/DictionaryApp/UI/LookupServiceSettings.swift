import Foundation
import Combine

enum LookupService: String, CaseIterable, Sendable {
    case offline, local, deepSeek
    var label: String { switch self { case .offline: OfflineChineseDictionary.label; case .local: "Ollama 本地"; case .deepSeek: "DeepSeek 云端" } }
}

/// Existing assistance-only credentials require consent before becoming the primary service.
/// Construction, navigation and persistence never access a key or a service.
@MainActor
final class LookupServiceSettings: ObservableObject {
    static let preference = "Dictionary.Lookup.service"
    static let localFallbackPreference = "Dictionary.Lookup.localFallback"
    @Published private var preferenceValue: LookupService?
    @Published private(set) var localFallbackEnabled: Bool
    @Published private(set) var cloudAvailable = false
    let isManaged: Bool
    private let persist: (String) -> Void
    private let persistLocalFallback: (Bool) -> Void
    private let changed: () -> Void

    init(saved: String?, localFallback: Bool? = nil, isManaged: Bool = false,
         persist: @escaping (String) -> Void = { _ in },
         persistLocalFallback: @escaping (Bool) -> Void = { _ in }, changed: @escaping () -> Void = {}) {
        let previous = saved.flatMap(LookupService.init(rawValue:))
        preferenceValue = previous
        localFallbackEnabled = localFallback ?? (previous == .local)
        self.isManaged = isManaged
        self.persist = persist
        self.persistLocalFallback = persistLocalFallback
        self.changed = changed
    }

    var selected: LookupService? {
        if preferenceValue == .deepSeek && cloudAvailable { return .deepSeek }
        if localFallbackEnabled { return .local }
        return preferenceValue == nil ? nil : .offline
    }
    var usesOfflineDictionary: Bool { !isManaged && (selected == nil || selected == .offline) }
    var needsSetup: Bool { usesOfflineDictionary }
    var label: String { isManaged ? "启动指定服务" : selected?.label ?? OfflineChineseDictionary.label }

    @discardableResult
    func choose(_ service: LookupService, cloudConsent: Bool = false) -> Bool {
        guard !isManaged else { return false }
        if service == .deepSeek {
            guard cloudAvailable && cloudConsent else { return false }
        } else {
            localFallbackEnabled = service == .local
        }
        // Preserve any legacy Ollama selection before promoting a key.
        persistLocalFallback(localFallbackEnabled)
        if preferenceValue != .deepSeek {
            preferenceValue = service
            persist(service.rawValue)
        }
        changed()
        return true
    }

    func setCloudAvailable(_ available: Bool) {
        cloudAvailable = available
        changed()
    }

    static func preview() -> LookupServiceSettings { .init(saved: LookupService.local.rawValue) }
}
