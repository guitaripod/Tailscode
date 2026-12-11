import Foundation
import MidgarCore
import Security
import TailscodeCore

/// Where the Pro week is remembered on this device: the days it has spent, the servers it lent, the servers the person
/// chose to keep connected, how many servers the free copy keeps afterwards, and whether the end note was shown. The days
/// are also kept in the keychain, because a reinstall would otherwise hand out another week; the item is never
/// synchronizable, so a week belongs to one device. Tests get a store that leaves the keychain alone.
struct ProWeekStore {
    private static let recordKey = "tailscode.proWeek.days"
    private static let lentKey = "tailscode.proWeek.lent"
    private static let picksKey = "tailscode.proWeek.picks"
    private static let keepsKey = "tailscode.proWeek.keeps"
    private static let endNoticeKey = "tailscode.proWeek.daysEndNoticeShown"
    private static let keychainService = "com.guitaripod.tailscode.proweek"
    private static let keychainAccount = "days"

    let defaults: UserDefaults
    let usesKeychain: Bool

    static func live(defaults: UserDefaults = .standard) -> ProWeekStore {
        ProWeekStore(defaults: defaults, usesKeychain: true)
    }

    /// The week as remembered. Where the keychain and the defaults disagree, as after a reinstall, the one further
    /// along stands.
    var record: ProWeek.Record {
        let local = defaults.data(forKey: Self.recordKey).flatMap(Self.decode)
        let kept = usesKeychain ? Self.keychainData().flatMap(Self.decode) : nil
        return [local, kept].compactMap { $0 }.max { Self.progress($0) < Self.progress($1) } ?? ProWeek.Record()
    }

    func save(_ record: ProWeek.Record) {
        guard let data = try? JSONEncoder().encode(record) else { return }
        defaults.set(data, forKey: Self.recordKey)
        if usesKeychain { Self.writeKeychain(data) }
    }

    var lent: Set<String> {
        get { Set(defaults.stringArray(forKey: Self.lentKey) ?? []) }
        nonmutating set { defaults.set(newValue.sorted(), forKey: Self.lentKey) }
    }

    var picks: [String] {
        get { defaults.stringArray(forKey: Self.picksKey) ?? [] }
        nonmutating set { defaults.set(newValue, forKey: Self.picksKey) }
    }

    var keeps: Int {
        get { defaults.integer(forKey: Self.keepsKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.keepsKey) }
    }

    var endNoticeShown: Bool {
        get { defaults.bool(forKey: Self.endNoticeKey) }
        nonmutating set { defaults.set(newValue, forKey: Self.endNoticeKey) }
    }

    #if DEBUG
        /// Forgets the week and everything it lent, keychain item included, for debug launches that restage it.
        func reset() {
            for key in [Self.recordKey, Self.lentKey, Self.picksKey, Self.keepsKey, Self.endNoticeKey] {
                defaults.removeObject(forKey: key)
            }
            if usesKeychain { SecItemDelete(Self.baseQuery as CFDictionary) }
        }
    #endif

    private static func decode(_ data: Data) -> ProWeek.Record? {
        try? JSONDecoder().decode(ProWeek.Record.self, from: data)
    }

    /// How far along a record is: over beats running, then the days spent.
    private static func progress(_ record: ProWeek.Record) -> Int {
        (record.isOver ? ProWeek.days + 1 : 0) + record.spent.count
    }

    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecUseDataProtectionKeychain as String: true,
        ]
    }

    private static func keychainData() -> Data? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    /// Adds the item, or replaces the days of one already there.
    private static func writeKeychain(_ data: Data) {
        var item = baseQuery
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        var status = SecItemAdd(item as CFDictionary, nil)
        if status == errSecDuplicateItem {
            status = SecItemUpdate(baseQuery as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        }
        if status != errSecSuccess {
            MidgarLog.notice("Pro week not written to the keychain: \(status)", category: .commerce)
        }
    }
}
