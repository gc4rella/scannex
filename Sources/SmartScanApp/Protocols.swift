import Foundation

@MainActor
protocol ScannerService: AnyObject {
    var deviceSummaries: [ScannerDeviceSummary] { get }
    var onDevicesChanged: (([ScannerDeviceSummary]) -> Void)? { get set }
    func startDiscovery()
    func stopDiscovery()
    func scan(options: ScanOptions, deviceId: String) async throws -> ScanJob
}

protocol ExportServiceProtocol: Sendable {
    func export(scanJob: ScanJob, as format: ExportFormat, baseFileName: String) throws -> ExportResult
    func cleanup(files: [URL])
}

@MainActor
protocol DriveAuthProviding: AnyObject {
    var authState: DriveAuthState? { get }
    func signIn() async throws -> DriveAuthState
    func signOut() throws
    func validAccessToken() async throws -> String
}

protocol DriveFolderProviding: Sendable {
    func listFolders(accessToken: String, query: String?) async throws -> [DriveFolder]
}

protocol DriveUploading: Sendable {
    func upload(files: [URL], to folder: DriveFolder, accessToken: String) async throws -> UploadResult
}

protocol TokenStore: Sendable {
    func read() throws -> DriveAuthState?
    func write(_ state: DriveAuthState) throws
    func delete() throws
}
