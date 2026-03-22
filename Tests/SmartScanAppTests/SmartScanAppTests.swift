import AppKit
import Foundation
import ImageCaptureCore
import Testing
@testable import SmartScanApp

@Suite("Smart Scan")
struct SmartScanAppTests {
    @Test("Capability mapping merges feeder and flatbed options")
    func capabilityMapping() {
        let feeder = FunctionalUnitCapabilities(
            type: .documentFeeder,
            resolutions: [200, 300],
            colorModes: [.color, .grayscale],
            pageSizes: [ScannerPageSize(id: "a4", title: "A4", documentTypeRawValue: 1)],
            supportsDuplex: true
        )
        let flatbed = FunctionalUnitCapabilities(
            type: .flatbed,
            resolutions: [300, 600],
            colorModes: [.blackAndWhite, .color],
            pageSizes: [ScannerPageSize(id: "letter", title: "US Letter", documentTypeRawValue: 3)],
            supportsDuplex: false
        )

        let summary = ScannerCapabilityMapper.summary(
            deviceID: "scanner-1",
            name: "Test Scanner",
            availableFunctionalUnitTypes: [.documentFeeder, .flatbed],
            capabilities: [feeder, flatbed]
        )
        #expect(summary.supportsAdf)
        #expect(summary.supportsFlatbed)
        #expect(summary.supportsDuplex)
        #expect(summary.resolutions == [200, 300, 600])
        #expect(summary.colorModes == [.color, .grayscale, .blackAndWhite])
        #expect(summary.pageSizes.map(\.title) == ["A4", "US Letter"])
    }

    @Test("Export service writes PDF and PNG files and cleans them up")
    func exportService() throws {
        let page1 = try makePage(index: 1, color: .red)
        let page2 = try makePage(index: 2, color: .blue)
        let job = ScanJob(deviceId: "scanner-1", pages: [page1, page2])
        let service = ExportService()

        let pdf = try service.export(scanJob: job, as: .pdf, baseFileName: "doc")
        let png = try service.export(scanJob: job, as: .png, baseFileName: "doc")

        #expect(pdf.fileURLs.count == 1)
        #expect(FileManager.default.fileExists(atPath: pdf.fileURLs[0].path))
        #expect(png.fileURLs.count == 2)
        #expect(FileManager.default.fileExists(atPath: png.fileURLs[0].path))

        service.cleanup(files: pdf.fileURLs + png.fileURLs)

        #expect(!FileManager.default.fileExists(atPath: pdf.fileURLs[0].path))
        #expect(!FileManager.default.fileExists(atPath: png.fileURLs[0].path))
    }

    @MainActor
    @Test("Auth service refreshes persisted expired tokens")
    func authRefresh() async throws {
        let tokenStore = InMemoryTokenStore()
        try tokenStore.write(
            DriveAuthState(
                accessToken: "expired",
                refreshToken: "refresh-token",
                expiry: Date().addingTimeInterval(-60)
            )
        )

        let transport = MockDriveTransport(responses: [
            .success(.init(
                data: #"{"access_token":"fresh-token","expires_in":3600}"#.data(using: .utf8)!,
                statusCode: 200
            ))
        ])

        let service = GoogleDriveAuthService(
            configuration: GoogleDriveConfiguration(clientID: "client-id", authBaseURL: URL(string: "https://example.com/auth")!, tokenURL: URL(string: "https://example.com/token")!, scope: "scope"),
            tokenStore: tokenStore,
            transport: transport
        )

        let token = try await service.validAccessToken()
        #expect(token == "fresh-token")
        let stored = try tokenStore.read()
        #expect(stored?.accessToken == "fresh-token")
        #expect(transport.requests.count == 1)
    }

    @Test("Upload service retries transient failure")
    func uploadRetry() async throws {
        let tempFile = FileManager.default.temporaryDirectory.appendingPathComponent("retry-test.txt")
        try Data("hello".utf8).write(to: tempFile)
        defer { try? FileManager.default.removeItem(at: tempFile) }

        let transport = MockDriveTransport(responses: [
            .success(.init(data: Data(), statusCode: 500)),
            .success(.init(data: #"{"id":"file-1","name":"retry-test.txt"}"#.data(using: .utf8)!, statusCode: 200))
        ])

        let service = GoogleDriveUploadService(transport: transport, maxAttempts: 3)
        let result = try await service.upload(
            files: [tempFile],
            to: DriveFolder(id: "folder-1", name: "Inbox", pathHint: "Google Drive"),
            accessToken: "token"
        )

        #expect(result.uploadedFileIds == ["file-1"])
        #expect(transport.requests.count == 2)
    }

    @MainActor
    @Test("View model handles multi-page PNG upload flow")
    func viewModelPNGFlow() async throws {
        let scannedPage1 = try makePage(index: 1, color: .red)
        let scannedPage2 = try makePage(index: 2, color: .green)
        let scanner = MockScannerService(
            devices: [
                ScannerDeviceSummary(
                    id: "scanner-1",
                    name: "Desk Scanner",
                    supportsAdf: true,
                    supportsFlatbed: true,
                    supportsDuplex: true,
                    resolutions: [300],
                    colorModes: [.color],
                    pageSizes: [ScannerPageSize(id: "a4", title: "A4", documentTypeRawValue: 1)]
                )
            ],
            nextJob: ScanJob(
                deviceId: "scanner-1",
                pages: [scannedPage1, scannedPage2]
            )
        )
        let auth = MockDriveAuthService(authState: DriveAuthState(accessToken: "token", refreshToken: "refresh", expiry: Date().addingTimeInterval(3600)))
        let folders = MockFolderService(folders: [DriveFolder(id: "folder-1", name: "Scans", pathHint: "Google Drive")])
        let uploads = MockUploadService()

        let viewModel = AppViewModel(
            scannerService: scanner,
            exportService: ExportService(),
            driveAuthService: auth,
            driveFolderService: folders,
            uploadService: uploads
        )

        viewModel.start()
        viewModel.scanOptions.outputFormat = .png
        await viewModel.refreshFolders()
        viewModel.openScannerPanel()
        viewModel.appendScannedPage(imageData: try Data(contentsOf: scannedPage1.tempImageURL))
        viewModel.appendScannedPage(imageData: try Data(contentsOf: scannedPage2.tempImageURL))
        await viewModel.exportAndUpload()

        #expect(uploads.lastUpload?.files.count == 2)
        #expect(uploads.lastUpload?.folder.id == "folder-1")
        #expect(viewModel.statusMessage.contains("Uploaded"))
    }
}

private func makePage(index: Int, color: NSColor) throws -> ScannedPage {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("smartscan-tests", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let url = directory.appendingPathComponent("page-\(UUID().uuidString).png")
    let image = NSImage(size: NSSize(width: 100, height: 140))
    image.lockFocus()
    color.setFill()
    NSBezierPath(rect: NSRect(x: 0, y: 0, width: 100, height: 140)).fill()
    image.unlockFocus()
    guard let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else {
        throw SmartScanError.exportFailed("Could not create the test image.")
    }
    try png.write(to: url)
    return ScannedPage(index: index, previewImage: image, tempImageURL: url)
}

private final class InMemoryTokenStore: @unchecked Sendable, TokenStore {
    private var state: DriveAuthState?

    func read() throws -> DriveAuthState? { state }
    func write(_ state: DriveAuthState) throws { self.state = state }
    func delete() throws { state = nil }
}

private final class MockDriveTransport: @unchecked Sendable, DriveTransport {
    struct Response {
        let data: Data
        let statusCode: Int
    }

    private let responses: [Result<Response, Error>]
    private(set) var requests: [URLRequest] = []
    private var index = 0

    init(responses: [Result<Response, Error>]) {
        self.responses = responses
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        requests.append(request)
        let response = responses[min(index, responses.count - 1)]
        index += 1
        switch response {
        case let .success(payload):
            let urlResponse = HTTPURLResponse(url: request.url!, statusCode: payload.statusCode, httpVersion: nil, headerFields: nil)!
            return (payload.data, urlResponse)
        case let .failure(error):
            throw error
        }
    }
}

@MainActor
private final class MockScannerService: ScannerService {
    var onDevicesChanged: (([ScannerDeviceSummary]) -> Void)?
    var deviceSummaries: [ScannerDeviceSummary]
    let nextJob: ScanJob

    init(devices: [ScannerDeviceSummary], nextJob: ScanJob) {
        self.deviceSummaries = devices
        self.nextJob = nextJob
    }

    func startDiscovery() {
        onDevicesChanged?(deviceSummaries)
    }

    func stopDiscovery() {}

    func scan(options: ScanOptions, deviceId: String) async throws -> ScanJob {
        nextJob
    }
}

private struct MockFolderService: DriveFolderProviding {
    let folders: [DriveFolder]

    func listFolders(accessToken: String, query: String?) async throws -> [DriveFolder] {
        folders
    }
}

@MainActor
private final class MockDriveAuthService: DriveAuthProviding {
    var authState: DriveAuthState?

    init(authState: DriveAuthState?) {
        self.authState = authState
    }

    func signIn() async throws -> DriveAuthState {
        guard let authState else {
            throw SmartScanError.driveNotAuthenticated
        }
        return authState
    }

    func signOut() throws {}

    func validAccessToken() async throws -> String {
        guard let authState else {
            throw SmartScanError.driveNotAuthenticated
        }
        return authState.accessToken
    }
}

private final class MockUploadService: @unchecked Sendable, DriveUploading {
    struct Payload {
        let files: [URL]
        let folder: DriveFolder
        let accessToken: String
    }

    private(set) var lastUpload: Payload?

    func upload(files: [URL], to folder: DriveFolder, accessToken: String) async throws -> UploadResult {
        lastUpload = Payload(files: files, folder: folder, accessToken: accessToken)
        return UploadResult(uploadedFileIds: files.map { $0.lastPathComponent }, uploadedFileNames: files.map { $0.lastPathComponent }, folderId: folder.id)
    }
}
