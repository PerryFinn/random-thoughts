import Foundation

/// One device-information request per peripheral per picker scan, including failed requests.
struct ProximityMetadataScan {
    struct DeviceInformation {
        var manufacturer: String?
        var model: String?
    }

    private(set) var information: [UUID: DeviceInformation] = [:]
    private(set) var pending: [UUID: Set<String>] = [:]

    mutating func begin(for id: UUID, known: DeviceInformation = .init()) -> Bool {
        guard information[id] == nil else { return false }
        information[id] = known
        guard known.manufacturer == nil || known.model == nil else { return false }
        pending[id] = []
        return true
    }

    mutating func remember(_ value: DeviceInformation, for id: UUID) {
        information[id] = value
    }

    mutating func expect(_ fields: Set<String>, from id: UUID) {
        guard pending[id] != nil else { return }
        pending[id] = fields
    }

    mutating func receivedLastField(_ field: String, from id: UUID) -> Bool {
        guard pending[id]?.remove(field) != nil else { return false }
        return pending[id]?.isEmpty == true
    }

    @discardableResult
    mutating func finish(_ id: UUID) -> Bool {
        pending.removeValue(forKey: id) != nil
    }
}
