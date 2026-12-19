import Foundation

/// A private pair of pipes. One JSON value per line, independent of pipe read sizes.
@MainActor
final class SettingsChannel<Incoming: Codable & Sendable, Outgoing: Codable & Sendable> {
    private let input: FileHandle
    private let output: FileHandle
    private let writer = DispatchQueue(label: "SettingsChannel.writer")
    private var buffer = Data()
    private var receive: ((Incoming) -> Void)?
    private var disconnected: (() -> Void)?
    private var stopped = false

    init(input: FileHandle, output: FileHandle) {
        self.input = input
        self.output = output
        // A window can close while the other process is still sending an update.
        _ = fcntl(output.fileDescriptor, F_SETNOSIGPIPE, 1)
    }

    func start(_ receive: @escaping (Incoming) -> Void, disconnected: @escaping () -> Void) {
        self.receive = receive
        self.disconnected = disconnected
        input.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            if chunk.isEmpty { handle.readabilityHandler = nil }
            DispatchQueue.main.async { [weak self] in self?.read(chunk) }
        }
    }

    func send(_ message: Outgoing) {
        guard !stopped else { return }
        // A model list can exceed the pipe capacity. Don't block the UI on either end.
        writer.async { [weak self, output] in
            do {
                var data = try JSONEncoder().encode(message)
                data.append(0x0A)
                try output.write(contentsOf: data)
            } catch {
                DispatchQueue.main.async { [weak self] in self?.stop() }
            }
        }
    }

    func sendBeforeExit(_ message: Outgoing) {
        guard !stopped else { return }
        send(message)
        // Flush the last request before AppKit exits. Waiting for a reply here would
        // block the main queue while AppKit is deciding whether to terminate.
        writer.sync {}
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        input.readabilityHandler = nil
        try? input.close()
        writer.async { [output] in try? output.close() }
        receive = nil
        disconnected?()
        disconnected = nil
    }

    private func read(_ chunk: Data) {
        guard !stopped else { return }
        guard !chunk.isEmpty else { return stop() }
        buffer.append(chunk)
        while let newline = buffer.firstIndex(of: 0x0A) {
            do {
                let message = try JSONDecoder().decode(Incoming.self, from: buffer[..<newline])
                buffer.removeSubrange(...newline)
                receive?(message)
            } catch {
                stop()
                return
            }
        }
    }
}
