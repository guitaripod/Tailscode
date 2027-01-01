import CodingAgentKit
import Darwin
import Foundation
import MidgarCore
import Network
import os

/// Waits for the computer being set up to introduce itself (`PairingCall`), so nobody has to scan, type or paste
/// anything. It is up only while setup is on screen, and reads one short line from each caller.
///
/// An incoming TCP connection takes no local network permission (Apple's TN3179), so the person is asked nothing.
final class ComputerListener: @unchecked Sendable {
    private static let mostCallers = 4
    /// How long one caller is given from its first byte to its answer.
    private static let patience: TimeInterval = 6
    private static let lookupPatience: TimeInterval = 2
    private static let retry: TimeInterval = 5

    private let queue = DispatchQueue(label: "com.guitaripod.tailscode.computer-listener")
    private let answer: @Sendable (PairingLink) async -> PairingCall.Answer
    private let changed: @Sendable (Bool) -> Void
    private var listener: NWListener?
    private var callers: [ObjectIdentifier: NWConnection] = [:]
    private var isWanted = false

    /// - Parameters:
    ///   - changed: whether computers can call now, said each time that changes.
    ///   - answer: what the setup screen makes of a computer that called.
    init(
        changed: @escaping @Sendable (Bool) -> Void,
        answer: @escaping @Sendable (PairingLink) async -> PairingCall.Answer
    ) {
        self.changed = changed
        self.answer = answer
    }

    func start() {
        queue.async {
            guard !self.isWanted else { return }
            self.isWanted = true
            self.listen()
        }
    }

    func stop() {
        queue.async {
            guard self.isWanted else { return }
            self.isWanted = false
            self.hangUp()
        }
    }

    private func listen() {
        guard isWanted, listener == nil, let port = NWEndpoint.Port(rawValue: UInt16(PairingCall.port)) else { return }
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        guard let listener = try? NWListener(using: parameters, on: port) else { return listenLater() }
        self.listener = listener
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            guard let self, let listener, listener === self.listener else { return }
            self.settle(state)
        }
        listener.newConnectionHandler = { [weak self] connection in self?.take(connection) }
        listener.start(queue: queue)
    }

    private func settle(_ state: NWListener.State) {
        switch state {
        case .ready:
            MidgarLog.info("setup listens for a computer", category: .connection)
            changed(true)
        case .failed(let error):
            MidgarLog.error("setup cannot listen for a computer: \(error)", category: .connection)
            hangUp()
            listenLater()
        case .waiting:
            changed(false)
        case .setup, .cancelled:
            break
        @unknown default:
            break
        }
    }

    private func listenLater() {
        queue.asyncAfter(deadline: .now() + Self.retry) { [weak self] in self?.listen() }
    }

    private func hangUp() {
        listener?.cancel()
        listener = nil
        callers.values.forEach { $0.cancel() }
        callers = [:]
        changed(false)
    }

    private func take(_ connection: NWConnection) {
        guard callers.count < Self.mostCallers, case .hostPort(let host, _) = connection.endpoint else {
            return connection.cancel()
        }
        let id = ObjectIdentifier(connection)
        callers[id] = connection
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.callers[id] = nil
            default: break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + Self.patience) { [weak connection] in connection?.cancel() }
        read(connection, from: "\(host)", held: Data())
    }

    private func read(_ connection: NWConnection, from address: String, held: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: PairingCall.maxLength) {
            [weak self] data, _, isComplete, error in
            guard let self else { return connection.cancel() }
            let held = held + (data ?? Data())
            guard !PairingCall.isWhole(held) else { return self.consider(held, on: connection, from: address) }
            guard error == nil, !isComplete, held.count < PairingCall.maxLength else { return connection.cancel() }
            self.read(connection, from: address, held: held)
        }
    }

    private func consider(_ line: Data, on connection: NWConnection, from address: String) {
        Task { [answer] in
            guard let link = await Self.link(in: line, from: address) else {
                MidgarLog.info("setup hung up on a caller that is no computer of a tailnet", category: .connection)
                return connection.cancel()
            }
            let reply = await answer(link)
            MidgarLog.info("setup told a computer \(reply.rawValue)", category: .connection)
            connection.send(content: reply.line, completion: .contentProcessed { _ in connection.cancel() })
        }
    }

    private static func link(in line: Data, from address: String) async -> PairingLink? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(
                    returning: PairingCall.link(in: line, from: address, addresses: Self.addresses(of:)))
            }
        }
    }

    /// What a host name leads to on this device, or nothing when the answer takes longer than a caller waits for.
    private static func addresses(of host: String) -> [String] {
        let found = OSAllocatedUnfairLock(initialState: [String]())
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            let addresses = Self.resolve(host)
            found.withLock { $0 = addresses }
            done.signal()
        }
        guard done.wait(timeout: .now() + lookupPatience) == .success else { return [] }
        return found.withLock { $0 }
    }

    private static func resolve(_ host: String) -> [String] {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM
        var head: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, nil, &hints, &head) == 0, let first = head else { return [] }
        defer { freeaddrinfo(head) }
        return sequence(first: first, next: { $0.pointee.ai_next }).compactMap { numeric($0.pointee) }
    }

    private static func numeric(_ info: addrinfo) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        guard
            getnameinfo(
                info.ai_addr, info.ai_addrlen, &buffer, socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0
        else { return nil }
        return String(validatingCString: buffer)
    }
}
