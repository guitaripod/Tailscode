import Foundation

/// Every name and address one machine is known by, so two saved servers can be told to be on the
/// same machine. One is saved under its MagicDNS name and the other under its tailnet address,
/// and comparing how the hosts are spelled answers "two machines" about one.
public enum MachineAddresses {
    public typealias Resolver = @Sendable (String) async -> Set<String>

    private static let lock = NSLock()
    nonisolated(unsafe) private static var known: [String: Set<String>] = [:]
    nonisolated(unsafe) private static var learning: Set<String> = []
    /// When a name nobody waits for was last looked up in vain, and what this computer's addresses were.
    nonisolated(unsafe) private static var missed: [String: (at: UInt64, own: Set<String>)] = [:]
    private static let restAfterMiss: UInt64 = 60_000_000_000
    nonisolated(unsafe) private static var held: (at: UInt64, addresses: Set<String>)?
    nonisolated(unsafe) static var resolver: Resolver = { await systemAddresses(of: $0) }

    /// Whether two hosts are one machine: some name or address of one is a name or address of
    /// the other.
    public static func same(_ host: String, _ other: String) async -> Bool {
        if normalized(host) == normalized(other) { return true }
        let spelled = await spellings(of: host)
        return !(await spellings(of: other)).isDisjoint(with: spelled)
    }

    /// Whether two hosts are one machine, or nil when that cannot be told now: they are spelled
    /// differently and one of them did not resolve (the tailnet is off, a name is gone). What is
    /// decided on the answer is undone only by hand, so "cannot tell" is never read as "two
    /// machines".
    public static func relation(_ host: String, _ other: String) async -> Bool? {
        if normalized(host) == normalized(other) { return true }
        let spelled = await resolved(host)
        let others = await resolved(other)
        guard let spelled, let others else { return nil }
        return !others.isDisjoint(with: spelled)
    }

    private static func resolved(_ host: String) async -> Set<String>? {
        let all = await spellings(of: host)
        return all.count > 1 || lock.withLock({ known[host] != nil }) ? all : nil
    }

    /// Every name and address a host is known by. A lookup that fails is not kept, so a machine
    /// asleep at launch is matched once it answers.
    static func spellings(of host: String) async -> Set<String> {
        if let held = lock.withLock({ known[host] }) { return held }
        let found = await resolver(host)
        var all = found
        all.insert(normalized(host))
        if !found.isEmpty { lock.withLock { known[host] = all } }
        return all
    }

    static func normalized(_ host: String) -> String {
        var name = host.lowercased()
        while name.hasSuffix(".") { name.removeLast() }
        return name
    }

    /// The host's addresses as the system resolves them, off the caller's thread: the tailnet's
    /// names resolve through MagicDNS, and an address resolves to itself.
    static func systemAddresses(of host: String) async -> Set<String> {
        await Task.detached(priority: .utility) { () -> Set<String> in
            var hints = addrinfo()
            hints.ai_family = AF_UNSPEC
            #if canImport(Darwin)
                hints.ai_socktype = SOCK_STREAM
            #else
                hints.ai_socktype = Int32(SOCK_STREAM.rawValue)
            #endif
            var list: UnsafeMutablePointer<addrinfo>?
            guard getaddrinfo(host, nil, &hints, &list) == 0, let first = list else { return [] }
            defer { freeaddrinfo(first) }
            var found: Set<String> = []
            var cursor: UnsafeMutablePointer<addrinfo>? = first
            while let node = cursor {
                if let text = node.pointee.ai_addr.flatMap({ numericHost($0) }) { found.insert(text) }
                cursor = node.pointee.ai_next
            }
            return found
        }.value
    }

    /// An address in figures, with the interface it belongs to where it is good on that one alone. Written
    /// out here because `getnameinfo` asks the system about each: 4 ms for a Mac's own, where this takes 0.1.
    private static func numericHost(_ address: UnsafePointer<sockaddr>) -> String? {
        var text = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        let raw = UnsafeRawPointer(address)
        var scope: UInt32 = 0
        switch Int32(address.pointee.sa_family) {
        case AF_INET:
            var held = raw.loadUnaligned(as: sockaddr_in.self).sin_addr
            guard inet_ntop(AF_INET, &held, &text, socklen_t(text.count)) != nil else { return nil }
        case AF_INET6:
            let whole = raw.loadUnaligned(as: sockaddr_in6.self)
            var held = whole.sin6_addr
            scope = whole.sin6_scope_id
            guard inet_ntop(AF_INET6, &held, &text, socklen_t(text.count)) != nil else { return nil }
        default: return nil
        }
        let figures = String(decoding: text.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        return scope == 0 ? figures : "\(figures)%\(scope)"
    }

    /// Whether a host is this very computer: a name it only has here, or one that resolves to an
    /// address one of its own interfaces holds.
    public static func isThisComputer(_ host: String) async -> Bool {
        isThisComputer(await spellings(of: host))
    }

    /// The same, from what is known of the host by now. Nothing is looked up, so a list drawn while the
    /// tailnet is silent never waits for a name that does not resolve.
    public static func isThisComputer(knownAs host: String) -> Bool {
        isThisComputer(lock.withLock { known[host] } ?? [normalized(host)])
    }

    /// Looks up the hosts nothing is known of yet, with nobody waiting. One that does not resolve is left
    /// alone for a minute, since a list asks every few seconds for as long as the tailnet is off, or until
    /// this computer's addresses are others, which is what the tailnet coming back looks like.
    /// - Returns: the looking up, nil where there is nothing to look up.
    @discardableResult
    static func learn(_ hosts: [String], holding own: Set<String> = ownLately()) -> Task<Void, Never>? {
        let now = DispatchTime.now().uptimeNanoseconds
        let unknown = lock.withLock {
            hosts.filter { host in
                known[host] == nil && missed[host].map { now > $0.at + restAfterMiss || $0.own != own } ?? true
                    && learning.insert(host).inserted
            }
        }
        guard !unknown.isEmpty else { return nil }
        return Task.detached(priority: .utility) {
            for host in unknown {
                _ = await spellings(of: host)
                lock.withLock {
                    learning.remove(host)
                    missed[host] = known[host] == nil ? (DispatchTime.now().uptimeNanoseconds, own) : nil
                }
            }
        }
    }

    private static func isThisComputer(_ spelled: Set<String>) -> Bool { spelled.contains(where: holds) }

    /// Whether a host is an address this computer holds now, or spelled as the computer that reads it. No
    /// name is, so nothing is looked up.
    static func holds(_ host: String) -> Bool { isLoopback(host) || ownLately().contains(normalized(host)) }

    /// Whether a host is spelled as the computer that reads it, which no other computer can use.
    public static func isLoopback(_ host: String?) -> Bool {
        guard let host = host.map(normalized) else { return false }
        return host == "localhost" || host == "::1"
            || host.hasPrefix("127.") && host.allSatisfy { $0 == "." || $0.isASCII && $0.isNumber }
    }

    /// This computer's addresses as they stood within the last second, for a question that is asked for
    /// every row of a list or every word that arrives.
    private static func ownLately() -> Set<String> {
        let now = DispatchTime.now().uptimeNanoseconds
        if let held = lock.withLock({ held }), now < held.at + 1_000_000_000 { return held.addresses }
        let addresses = own()
        lock.withLock { held = (now, addresses) }
        return addresses
    }

    /// The addresses this computer's interfaces hold now, loopback and tailnet among them.
    public static func own() -> Set<String> {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return [] }
        defer { freeifaddrs(first) }
        var found: Set<String> = []
        for entry in sequence(first: first, next: { $0.pointee.ifa_next }) {
            if let text = entry.pointee.ifa_addr.flatMap({ numericHost($0) }) { found.insert(text) }
        }
        return found
    }

    /// This computer's address on its tailnet, nil while no interface of its own holds one. A connection
    /// from here to that address needs the interface, so nothing else has to be asked.
    public static func onTailnet(among held: Set<String> = own()) -> String? {
        held.filter(HostAddress.isInTailnetRange).min()
    }

    static func forgetAllForTesting() {
        lock.withLock { known = [:] }
    }
}
