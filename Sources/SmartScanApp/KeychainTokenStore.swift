import Foundation
import Security

struct KeychainTokenStore: TokenStore {
    private let service = "com.smartscan.google-drive"
    private let account = "default"

    func read() throws -> DriveAuthState? {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne
        ]

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        if status == errSecItemNotFound {
            return nil
        }

        guard status == errSecSuccess, let data = result as? Data else {
            throw SmartScanError.uploadFailed("Could not read the saved Google Drive session.")
        }

        return try JSONDecoder().decode(DriveAuthState.self, from: data)
    }

    func write(_ state: DriveAuthState) throws {
        let data = try JSONEncoder().encode(state)
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ]

        let attributes: [CFString: Any] = [
            kSecValueData: data
        ]

        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            let createQuery: [CFString: Any] = query.merging(attributes) { _, new in new }
            let addStatus = SecItemAdd(createQuery as CFDictionary, nil)
            guard addStatus == errSecSuccess else {
                throw SmartScanError.uploadFailed("Could not store the Google Drive session.")
            }
            return
        }

        guard status == errSecSuccess else {
            throw SmartScanError.uploadFailed("Could not update the Google Drive session.")
        }
    }

    func delete() throws {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw SmartScanError.uploadFailed("Could not remove the saved Google Drive session.")
        }
    }
}
