import Foundation
import Testing
@testable import random_thoughts

@MainActor
final class IsolatedTestEnvironment {
    let directory: URL
    let defaults: UserDefaults
    let clock = ControlledClock()
    let transport = SyntheticTransport()
    private let suiteName = "com.perryfinn.random-thoughts.isolated.\(UUID().uuidString)"
    private var isClosed = false

    init() throws {
        let variables = ProcessInfo.processInfo.environment
        guard let root = variables["RANDOM_THOUGHTS_TEST_ROOT"],
              variables["CFFIXED_USER_HOME"] == root + "/home",
              let defaults = UserDefaults(suiteName: suiteName) else {
            throw EnvironmentError.missingIsolation
        }
        directory = URL(fileURLWithPath: root, isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        self.defaults = defaults
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    var intelligenceService: IntelligenceService {
        // URLSession download tasks ignore TMPDIR on macOS. Keep the fixture inside the test sandbox.
        IntelligenceService(endpoint: transport.endpoint) { [transport, directory] request in
            let (data, response) = try await transport.session.data(for: request)
            let file = directory.appendingPathComponent(UUID().uuidString)
            try data.write(to: file)
            return (file, response)
        }
    }

    func makeIntelligenceStore() -> IntelligenceStore {
        IntelligenceStore(
            fetchOverview: intelligenceService.fetch,
            defaults: defaults,
            now: { self.clock.now },
            sleep: { try await self.clock.sleep(for: $0) }
        )
    }

    func close() {
        guard !isClosed else { return }
        isClosed = true
        transport.close()
        clock.cancelAll()
        defaults.removePersistentDomain(forName: suiteName)
        do {
            try FileManager.default.removeItem(at: directory)
        } catch {
            Issue.record("Failed to remove the isolated test directory")
        }
    }

    private enum EnvironmentError: Error {
        case missingIsolation
    }
}

@MainActor
final class ControlledClock {
    private(set) var now = Date(timeIntervalSince1970: 1_000)
    private var sleepCount = 0
    private var sleepers: [UUID: (Date, CheckedContinuation<Void, any Error>)] = [:]
    private var observers: [(Int, CheckedContinuation<Void, Never>)] = []

    func sleep(for seconds: TimeInterval) async throws {
        try Task.checkCancellation()
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                guard !Task.isCancelled else {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                sleepers[id] = (now.addingTimeInterval(seconds), continuation)
                sleepCount += 1
                let ready = observers.filter { $0.0 <= sleepCount }
                observers.removeAll { $0.0 <= sleepCount }
                ready.forEach { $0.1.resume() }
            }
        } onCancel: {
            Task { @MainActor in
                self.sleepers.removeValue(forKey: id)?.1.resume(throwing: CancellationError())
            }
        }
    }

    func waitForSleep(number: Int) async {
        guard sleepCount < number else { return }
        await withCheckedContinuation { observers.append((number, $0)) }
    }

    func advance(by seconds: TimeInterval) {
        now = now.addingTimeInterval(seconds)
        let ready = sleepers.filter { $0.value.0 <= now }.map(\.key)
        ready.forEach { sleepers.removeValue(forKey: $0)?.1.resume() }
    }

    func elapseWithoutScheduling(by seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }

    func cancelAll() {
        let pending = sleepers.values.map(\.1)
        sleepers.removeAll()
        pending.forEach { $0.resume(throwing: CancellationError()) }
        observers.forEach { $0.1.resume() }
        observers.removeAll()
    }
}
