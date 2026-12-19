import Foundation
import Security
import Testing
@testable import random_thoughts

@MainActor
struct ProximityIsolationTests {
    @Test func monitoringWaitsForNearbySignalsBeforeStartingTheLossTimeout() {
        let start = Date(timeIntervalSince1970: 100)
        let configuration = ProximityConfiguration.default
        var detector = ProximityPresenceDetector()
        #expect(!detector.isPresent)
        #expect(detector.tick(at: start.addingTimeInterval(61), configuration: configuration).transition == nil)
        _ = detector.receive(rssi: -95, at: start.addingTimeInterval(62), configuration: configuration)
        #expect(detector.tick(at: start.addingTimeInterval(70), configuration: configuration).transition == nil)
        _ = detector.receive(rssi: -50, at: start.addingTimeInterval(71), configuration: configuration)
        #expect(!detector.isPresent)
        #expect(detector.tick(at: start.addingTimeInterval(132), configuration: configuration).transition == nil)

        _ = detector.receive(rssi: -55, at: start.addingTimeInterval(133), configuration: configuration)
        #expect(!detector.isPresent)
        _ = detector.receive(rssi: -55, at: start.addingTimeInterval(135), configuration: configuration)
        #expect(detector.isPresent)
        let loss = detector.tick(at: start.addingTimeInterval(195), configuration: configuration)
        #expect(loss.signalWasLost)
        #expect(loss.transition == .lost)
    }

    @Test func invalidSamplesLetTheSignalExpireAndAValidSampleRestoresPresence() {
        let start = Date(timeIntervalSince1970: 100)
        let configuration = ProximityConfiguration.default
        var detector = ProximityPresenceDetector()
        _ = detector.receive(rssi: -45, at: start.addingTimeInterval(-2), configuration: configuration)
        _ = detector.receive(rssi: -45, at: start, configuration: configuration)
        let invalid: [(Int, Error?)] = [(127, nil), (-128, nil), (21, nil), (-45, URLError(.unknown))]
        for (value, error) in invalid {
            let sample = ProximityPresenceDetector.validRSSI(value, error: error)
            #expect(sample == nil)
            if let sample {
                _ = detector.receive(rssi: sample, at: start.addingTimeInterval(59), configuration: configuration)
            }
        }
        #expect(detector.tick(at: start.addingTimeInterval(60), configuration: configuration).transition == .lost)
        for value in [-127, -45, 0, 20] {
            #expect(ProximityPresenceDetector.validRSSI(value) == value)
        }
        #expect(detector.receive(rssi: -45, at: start.addingTimeInterval(61), configuration: configuration).transition == .close)
    }

    @Test func onlyOneConfirmationConsumesAnAttemptAndTheBoundaryUsesNotificationTime() {
        let start = Date(timeIntervalSince1970: 100)
        var cycle = ProximityScreenUnlockPolicy()
        cycle.passwordEntered(at: start)
        #expect(cycle.confirm(at: start, isScreenLocked: true) == nil)
        #expect(cycle.confirm(at: start.addingTimeInterval(9.9), isScreenLocked: false) == .automatic)
        #expect(cycle.confirm(at: start.addingTimeInterval(12), isScreenLocked: false) == nil)

        cycle.screenDidLock()
        cycle.passwordEntered(at: start)
        #expect(cycle.confirm(at: start.addingTimeInterval(10), isScreenLocked: false) == .manual)
        cycle.screenDidLock()
        #expect(cycle.confirm(at: start, isScreenLocked: false) == .manual)
    }

    @Test func metadataIsRequestedOnceUntilRescanEvenIfAReadOrConnectionFails() {
        let phone = UUID()
        let watch = UUID()
        var scan = ProximityMetadataScan()
        #expect(scan.begin(for: phone) == true)
        #expect(scan.begin(for: phone) == false)
        scan.expect(["manufacturer", "model"], from: phone)
        #expect(scan.receivedLastField("manufacturer", from: phone) == false)
        #expect(scan.receivedLastField("manufacturer", from: phone) == false)
        #expect(scan.receivedLastField("model", from: phone) == true)
        let known = ProximityMetadataScan.DeviceInformation(manufacturer: "厂商", model: "型号")
        scan.remember(known, for: phone)
        #expect(scan.finish(phone) == true)
        #expect(scan.begin(for: phone) == false)
        #expect(scan.information[phone]?.model == "型号")
        #expect(scan.begin(for: watch) == true)
        #expect(scan.finish(watch) == true)
        #expect(scan.begin(for: watch) == false)

        scan = ProximityMetadataScan()
        #expect(scan.begin(for: phone, known: known) == false)
        #expect(scan.begin(for: watch) == true)
        scan.expect(["model"], from: watch)
        #expect(scan.receivedLastField("model", from: watch) == true)
        #expect(scan.finish(watch) == true)
    }

    @Test func automaticUnlockRequiresASelectedDeviceAndAPasswordAction() {
        var config = ProximityConfiguration.default
        config.approachAction = .unlock
        #expect(!ProximityAutomaticUnlockPolicy.isEnabled(configuration: config))
        config.selectedDeviceID = UUID()
        #expect(ProximityAutomaticUnlockPolicy.isEnabled(configuration: config))
        config.approachAction = .wake
        #expect(!ProximityAutomaticUnlockPolicy.isEnabled(configuration: config))
    }

    @Test(arguments: [errSecSuccess, errSecAuthFailed, errSecItemNotFound])
    func savesKeychainPasswordWithoutRemovingExistingData(updateStatus: OSStatus) {
        let query = [String(kSecAttrService): "fixture", String(kSecAttrAccount): "account"]
        var stored: Data? = updateStatus == errSecItemNotFound ? nil : Data("old".utf8)
        let newData = Data("new".utf8)
        var addCount = 0
        let status = ProximityPasswordItem.save("new", matching: query) { search, attributes in
            #expect(search as NSDictionary == query as NSDictionary)
            let data = (attributes as NSDictionary)[kSecValueData] as? Data
            #expect(data == newData)
            if updateStatus == errSecSuccess { stored = data }
            return updateStatus
        } add: { item in
            addCount += 1
            let attributes = item as NSDictionary
            #expect(attributes[kSecAttrAccount] as? String == "account")
            #expect(attributes[kSecAttrService] as? String == "fixture")
            stored = attributes[kSecValueData] as? Data
            return errSecSuccess
        }
        #expect(addCount == (updateStatus == errSecItemNotFound ? 1 : 0))
        #expect(stored == (updateStatus == errSecAuthFailed ? Data("old".utf8) : newData))
        #expect(status == (updateStatus == errSecAuthFailed ? errSecAuthFailed : errSecSuccess))
    }

    @Test func propagatesFailureToAddAMissingKeychainItem() {
        let status = ProximityPasswordItem.save("new", matching: [:], update: { _, _ in errSecItemNotFound },
                                              add: { _ in errSecInteractionNotAllowed })
        #expect(status == errSecInteractionNotAllowed)
    }
}
