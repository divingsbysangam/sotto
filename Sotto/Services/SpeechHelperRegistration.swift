import Foundation
import Observation
import ServiceManagement

enum SpeechHelperRegistrationState: Equatable {
    case disabled, unavailable, notRegistered, needsApproval, enabled
}

@MainActor
protocol SpeechHelperServiceManaging {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister(completion: @escaping (Error?) -> Void)
}

@MainActor
private struct SystemSpeechHelperService: SpeechHelperServiceManaging {
    let service: SMAppService
    var status: SMAppService.Status { service.status }
    func register() throws { try service.register() }
    func unregister(completion: @escaping (Error?) -> Void) { service.unregister(completionHandler: completion) }
}

@MainActor
@Observable
final class SpeechHelperRegistration {
    static let shared = SpeechHelperRegistration()
    private(set) var state: SpeechHelperRegistrationState = .notRegistered
    @ObservationIgnored private let service: any SpeechHelperServiceManaging
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let bundlePath: String
    @ObservationIgnored private let build: String
    @ObservationIgnored private let testing: Bool
    private let buildKey = "speechHelperRegisteredBuild"
    private let pathKey = "speechHelperRegisteredPath"

    init(service: (any SpeechHelperServiceManaging)? = nil,
         defaults: UserDefaults = .standard,
         bundlePath: String = Bundle.main.bundleURL.standardizedFileURL.path,
         build: String = SpeechBuildStamp.current,
         testing: Bool = ProcessInfo.processInfo.environment["SOTTO_TESTING"] == "1") {
        self.service = service ?? SystemSpeechHelperService(service: .agent(plistName: "\(speechHelperLabel).plist"))
        self.defaults = defaults
        self.bundlePath = bundlePath
        self.build = build
        self.testing = testing
    }

    static func canRegister(path: String, testing: Bool) -> Bool {
        !testing && !path.contains("/AppTranslocation/") && !path.contains("/DerivedData/") && !path.contains("/build/DerivedData/")
    }

    func refresh(enabled: Bool) {
        guard enabled else { state = .disabled; return }
        guard Self.canRegister(path: bundlePath, testing: testing), !build.isEmpty else {
            state = .unavailable; return
        }
        switch service.status {
        case .enabled: state = .enabled
        case .requiresApproval: state = .needsApproval
        case .notRegistered, .notFound: state = .notRegistered
        @unknown default: state = .unavailable
        }
    }

    func ensureRegistered(enabled: Bool) async -> Bool {
        refresh(enabled: enabled)
        guard enabled, state != .unavailable, state != .needsApproval else { return false }
        let previousBuild = defaults.string(forKey: buildKey)
        let previousPath = defaults.string(forKey: pathKey)
        if state == .enabled, previousBuild == build, previousPath == bundlePath { return true }
        do {
            if state == .enabled || (previousBuild != nil && (previousBuild != build || previousPath != bundlePath)) {
                do { try await unregister() }
                catch {
                    // A job already removed by the installer needs no further cleanup.
                    if service.status == .enabled || service.status == .requiresApproval { throw error }
                }
                try await Task.sleep(nanoseconds: 500_000_000)
            }
            try Task.checkCancellation()
            try service.register()
            refresh(enabled: true)
            guard state == .enabled else { return false }
            defaults.set(build, forKey: buildKey)
            defaults.set(bundlePath, forKey: pathKey)
            return true
        } catch {
            refresh(enabled: true)
            if state == .enabled { state = .unavailable }
            return false
        }
    }

    func disable() async throws {
        if service.status == .enabled || service.status == .requiresApproval { try await unregister() }
        defaults.removeObject(forKey: buildKey)
        defaults.removeObject(forKey: pathKey)
        state = .disabled
    }

    private func unregister() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            service.unregister { error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume() }
            }
        }
    }
}
