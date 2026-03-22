import Foundation

struct GoogleDriveConfiguration {
    let clientID: String
    let authBaseURL: URL
    let tokenURL: URL
    let scope: String

    private static let clientIDKey = "SmartScan_GoogleClientID"

    static var savedClientID: String? {
        get {
            let stored = UserDefaults.standard.string(forKey: clientIDKey) ?? ""
            if stored.isEmpty {
                // Fall back to env var for backwards compatibility
                let env = ProcessInfo.processInfo.environment["SMART_SCAN_GOOGLE_CLIENT_ID"]
                    ?? ProcessInfo.processInfo.environment["GOOGLE_DRIVE_CLIENT_ID"]
                    ?? ""
                return env.isEmpty ? nil : env
            }
            return stored
        }
        set {
            UserDefaults.standard.set(newValue, forKey: clientIDKey)
        }
    }

    static func load() throws -> GoogleDriveConfiguration {
        guard let clientID = savedClientID, !clientID.isEmpty else {
            throw SmartScanError.configurationMissing("Enter your Google OAuth Client ID in the settings below.")
        }

        return GoogleDriveConfiguration(
            clientID: clientID,
            authBaseURL: URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!,
            tokenURL: URL(string: "https://oauth2.googleapis.com/token")!,
            scope: "https://www.googleapis.com/auth/drive.file"
        )
    }
}
