import Foundation
import Security

/// Student ID and password, kept in the iOS Keychain.
enum Credentials {
    private static let service = Bundle.main.bundleIdentifier ?? "WifiConnect"

    static var studentID: String {
        get { read("studentID") }
        set { write(newValue, for: "studentID") }
    }

    static var password: String {
        get { read("password") }
        set { write(newValue, for: "password") }
    }

    static var isConfigured: Bool { !studentID.isEmpty && !password.isEmpty }

    /// Other saved accounts, as JSON (see `Accounts`).
    static var savedAccounts: String {
        get { read("savedAccounts", testable: false) }
        set { write(newValue, for: "savedAccounts") }
    }

    private static func query(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    private static func read(_ account: String, testable: Bool = true) -> String {
        #if DEBUG
        // Unsigned simulator builds (used for screenshots and tests) can't use the Keychain.
        let defaults = UserDefaults.standard
        if !testable, defaults.string(forKey: "testStudentID") != nil || defaults.string(forKey: "demoStudentID") != nil {
            return defaults.string(forKey: "demoSavedAccounts") ?? ""
        }
        if let testID = defaults.string(forKey: "testStudentID") {
            return account == "studentID" ? testID : (defaults.string(forKey: "testPassword") ?? "")
        }
        if let demoID = defaults.string(forKey: "demoStudentID") {
            return account == "studentID" ? demoID : "password"
        }
        #endif
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    private static func write(_ value: String, for account: String) {
        guard !value.isEmpty else {
            SecItemDelete(query(account) as CFDictionary)
            return
        }
        // Update in place rather than delete and re-add: with a save on every keystroke, a re-add
        // that failed left the previous value behind (the last digit of the ID went missing).
        let data = Data(value.utf8)
        var status = SecItemUpdate(query(account) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var q = query(account)
            q[kSecValueData as String] = data
            // Readable after the first unlock so the Shortcuts automation works with the phone in your pocket.
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            status = SecItemAdd(q as CFDictionary, nil)
        }
        if status != errSecSuccess {
            print("WifiConnect: couldn't save \(account) to the Keychain (\(status))")
        }
    }
}

/// Another student ID and password you can switch to, e.g. a second account.
struct SavedAccount: Codable, Identifiable, Equatable {
    var studentID: String
    var password: String
    var id: String { studentID }
}

/// More than one account: the one in use is `Credentials`; the others wait here.
enum Accounts {
    static var others: [SavedAccount] {
        get {
            (try? JSONDecoder().decode([SavedAccount].self, from: Data(Credentials.savedAccounts.utf8))) ?? []
        }
        set {
            let json = (try? JSONEncoder().encode(newValue)).map { String(decoding: $0, as: UTF8.self) } ?? ""
            Credentials.savedAccounts = newValue.isEmpty ? "" : json
        }
    }

    /// Puts the account in use aside, so a new one can be typed in.
    static func keepCurrentAndStartNew() {
        guard Credentials.isConfigured else { return }
        let current = SavedAccount(studentID: Credentials.studentID, password: Credentials.password)
        others = [current] + others.filter { $0.studentID != current.studentID }
        Credentials.studentID = ""
        Credentials.password = ""
    }

    /// Uses `account` from now on; the one in use goes into the saved list.
    static func switchTo(_ account: SavedAccount) {
        var list = others.filter { $0.studentID != account.studentID }
        if Credentials.isConfigured, Credentials.studentID != account.studentID {
            list.insert(SavedAccount(studentID: Credentials.studentID, password: Credentials.password), at: 0)
        }
        others = list
        Credentials.studentID = account.studentID
        Credentials.password = account.password
    }

    static func remove(_ account: SavedAccount) {
        others = others.filter { $0.studentID != account.studentID }
    }
}
