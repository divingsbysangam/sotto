import Foundation
import ServiceManagement
import XCTest
@testable import Sotto

@MainActor
final class SpeechHelperRegistrationTests: XCTestCase {
    private func defaults() -> UserDefaults {
        let name = "sotto.registration.test.\(UUID())"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    func testRequiresApprovalDoesNotRegister() async {
        let service = FakeHelperService(status: .requiresApproval)
        let registration = SpeechHelperRegistration(service: service, defaults: defaults(), bundlePath: "/Applications/Sotto.app", build: "15", testing: false)
        let result = await registration.ensureRegistered(enabled: true)
        XCTAssertFalse(result)
        XCTAssertEqual(registration.state, .needsApproval)
        XCTAssertEqual(service.actions, [])
    }

    func testChangedBuildUnregistersThenRegisters() async {
        let values = defaults()
        values.set("14", forKey: "speechHelperRegisteredBuild")
        values.set("/Applications/Sotto.app", forKey: "speechHelperRegisteredPath")
        let service = FakeHelperService(status: .enabled)
        let registration = SpeechHelperRegistration(service: service, defaults: values, bundlePath: "/Applications/Sotto.app", build: "15", testing: false)
        let result = await registration.ensureRegistered(enabled: true)
        XCTAssertTrue(result)
        XCTAssertEqual(service.actions, ["unregister", "register"])
        XCTAssertEqual(values.string(forKey: "speechHelperRegisteredBuild"), "15")
    }

    func testMatchingBuildKeepsWarmHelper() async {
        let values = defaults()
        values.set("15", forKey: "speechHelperRegisteredBuild")
        values.set("/Applications/Sotto.app", forKey: "speechHelperRegisteredPath")
        let service = FakeHelperService(status: .enabled)
        let registration = SpeechHelperRegistration(service: service, defaults: values, bundlePath: "/Applications/Sotto.app", build: "15", testing: false)
        let result = await registration.ensureRegistered(enabled: true)
        XCTAssertTrue(result)
        XCTAssertEqual(service.actions, [])
    }

    func testChangedBuildCleansUpAJobAlreadyStoppedByInstaller() async {
        let values = defaults()
        values.set("14:old", forKey: "speechHelperRegisteredBuild")
        values.set("/Applications/Sotto.app", forKey: "speechHelperRegisteredPath")
        let service = FakeHelperService(status: .notRegistered)
        let registration = SpeechHelperRegistration(service: service, defaults: values, bundlePath: "/Applications/Sotto.app", build: "14:new", testing: false)
        let result = await registration.ensureRegistered(enabled: true)
        XCTAssertTrue(result)
        XCTAssertEqual(service.actions, ["unregister", "register"])
    }

    func testBuildStampDistinguishesSameVersionRebuilds() {
        XCTAssertNotEqual(SpeechBuildStamp.value(version: "14", stamp: "one"), SpeechBuildStamp.value(version: "14", stamp: "two"))
        XCTAssertEqual(SpeechBuildStamp.value(version: "14", stamp: nil), "14")
    }

    func testDisabledAndTranslocatedNeverRegister() async {
        let service = FakeHelperService(status: .notRegistered)
        let registration = SpeechHelperRegistration(service: service, defaults: defaults(), bundlePath: "/private/AppTranslocation/123/Sotto.app", build: "15", testing: false)
        let enabledResult = await registration.ensureRegistered(enabled: true)
        XCTAssertFalse(enabledResult)
        XCTAssertEqual(registration.state, .unavailable)
        let disabledResult = await registration.ensureRegistered(enabled: false)
        XCTAssertFalse(disabledResult)
        XCTAssertEqual(registration.state, .disabled)
        XCTAssertEqual(service.actions, [])
    }
}

@MainActor
final class FakeHelperService: SpeechHelperServiceManaging {
    var status: SMAppService.Status
    var actions: [String] = []
    init(status: SMAppService.Status) { self.status = status }
    func register() throws { actions.append("register"); status = .enabled }
    func unregister(completion: @escaping (Error?) -> Void) { actions.append("unregister"); status = .notRegistered; completion(nil) }
}
