import Foundation
import SwiftUI

@MainActor
final class AppViewModel: ObservableObject {
    @Published var devices: [ScannerDeviceSummary] = []
    @Published var selectedDeviceID: String?
    @Published var scanOptions = ScanOptions(
        source: .adf,
        duplex: false,
        colorMode: .color,
        resolutionDpi: 300,
        pageSize: nil,
        outputFormat: .pdf
    )
    @Published var currentScanJob: ScanJob?
    @Published var exportResult: ExportResult?
    @Published var driveFolders: [DriveFolder] = []
    @Published var selectedDriveFolder: DriveFolder?
    @Published var folderSearchQuery = ""
    @Published var statusMessage = "Connect a scanner to begin."
    @Published var errorMessage: String?
    @Published var isScanning = false
    @Published var isUploading = false
    @Published var isAuthenticating = false
    @Published var isDriveConnected = false
    @Published var googleClientID: String {
        didSet {
            let trimmed = googleClientID.trimmingCharacters(in: .whitespacesAndNewlines)
            GoogleDriveConfiguration.savedClientID = trimmed.isEmpty ? nil : trimmed
            reconfigureDriveAuth()
        }
    }
    @Published var selectedLocalFolder: URL? {
        didSet {
            if let url = selectedLocalFolder {
                // Store as security-scoped bookmark so it persists across launches
                if let bookmark = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
                    UserDefaults.standard.set(bookmark, forKey: "SmartScan_LocalFolderBookmark")
                }
            } else {
                UserDefaults.standard.removeObject(forKey: "SmartScan_LocalFolderBookmark")
            }
        }
    }
    @Published var isSavingLocally = false
    @Published private(set) var logPath = AppLogger.shared.logPath

    private let scannerService: ScannerService
    private let exportService: ExportServiceProtocol
    private var driveAuthService: DriveAuthProviding
    private let driveFolderService: DriveFolderProviding
    private let uploadService: DriveUploading
    private let transport: DriveTransport
    private let tokenStore: TokenStore
    private var activeScanTask: Task<Void, Never>?
    private var activeUploadTask: Task<Void, Never>?

    init(
        scannerService: ScannerService,
        exportService: ExportServiceProtocol,
        driveAuthService: DriveAuthProviding,
        driveFolderService: DriveFolderProviding,
        uploadService: DriveUploading,
        transport: DriveTransport,
        tokenStore: TokenStore
    ) {
        self.scannerService = scannerService
        self.exportService = exportService
        self.driveAuthService = driveAuthService
        self.driveFolderService = driveFolderService
        self.uploadService = uploadService
        self.transport = transport
        self.tokenStore = tokenStore
        self.googleClientID = GoogleDriveConfiguration.savedClientID ?? ""

        // Restore saved local folder from bookmark
        if let bookmarkData = UserDefaults.standard.data(forKey: "SmartScan_LocalFolderBookmark") {
            var isStale = false
            if let url = try? URL(resolvingBookmarkData: bookmarkData, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale) {
                if url.startAccessingSecurityScopedResource() {
                    self.selectedLocalFolder = url
                }
            }
        }

        scannerService.onDevicesChanged = { [weak self] devices in
            guard let self else { return }
            self.devices = devices
            if self.selectedDeviceID == nil {
                self.selectedDeviceID = devices.first?.id
            }
            self.alignOptionsToSelectedDevice()
            AppLogger.shared.debug("Scanner device list updated: \(devices.map(\.name))")
        }
        isDriveConnected = driveAuthService.authState != nil
        AppLogger.shared.info("Smart Scan initialized. Log file: \(logPath)")
    }

    static func bootstrap() -> AppViewModel {
        let transport = URLSessionDriveTransport()
        let tokenStore = KeychainTokenStore()
        let configuration = try? GoogleDriveConfiguration.load()
        let driveAuthService: DriveAuthProviding
        if let configuration {
            driveAuthService = GoogleDriveAuthService(
                configuration: configuration,
                tokenStore: tokenStore,
                transport: transport
            )
        } else {
            driveAuthService = UnconfiguredDriveAuthService()
        }

        return AppViewModel(
            scannerService: ImageCaptureScannerService(),
            exportService: ExportService(),
            driveAuthService: driveAuthService,
            driveFolderService: GoogleDriveFolderService(transport: transport),
            uploadService: GoogleDriveUploadService(transport: transport),
            transport: transport,
            tokenStore: tokenStore
        )
    }

    private func reconfigureDriveAuth() {
        if let configuration = try? GoogleDriveConfiguration.load() {
            driveAuthService = GoogleDriveAuthService(
                configuration: configuration,
                tokenStore: tokenStore,
                transport: transport
            )
            isDriveConnected = driveAuthService.authState != nil
            AppLogger.shared.info("Google Drive reconfigured with new Client ID")
        } else {
            driveAuthService = UnconfiguredDriveAuthService()
            isDriveConnected = false
        }
    }

    var selectedDevice: ScannerDeviceSummary? {
        devices.first(where: { $0.id == selectedDeviceID })
    }

    func start() {
        AppLogger.shared.info("Starting scanner discovery")
        scannerService.startDiscovery()
        statusMessage = "Discovering scanners..."
    }

    func stop() {
        scannerService.stopDiscovery()
    }

    func alignOptionsToSelectedDevice() {
        guard let selectedDevice else { return }
        AppLogger.shared.debug("Aligning UI options to device '\(selectedDevice.name)' | adf=\(selectedDevice.supportsAdf) flatbed=\(selectedDevice.supportsFlatbed) duplex=\(selectedDevice.supportsDuplex)")

        if scanOptions.source == .adf, !selectedDevice.supportsAdf {
            scanOptions.source = selectedDevice.supportsFlatbed ? .flatbed : .adf
        }

        if scanOptions.source == .flatbed, !selectedDevice.supportsFlatbed {
            scanOptions.source = selectedDevice.supportsAdf ? .adf : .flatbed
        }

        if !selectedDevice.resolutions.contains(scanOptions.resolutionDpi) {
            scanOptions.resolutionDpi = selectedDevice.resolutions.first ?? 300
        }

        if !selectedDevice.colorModes.contains(scanOptions.colorMode) {
            scanOptions.colorMode = selectedDevice.colorModes.first ?? .color
        }

        if let pageSize = scanOptions.pageSize,
           !selectedDevice.pageSizes.contains(pageSize) {
            scanOptions.pageSize = nil
        }

        if !selectedDevice.supportsDuplex {
            scanOptions.duplex = false
        }
    }

    func connectDrive() async {
        isAuthenticating = true
        errorMessage = nil
        do {
            _ = try await driveAuthService.signIn()
            isDriveConnected = true
            statusMessage = "Google Drive connected."
            AppLogger.shared.info("Google Drive connected successfully")
            await refreshFolders()
        } catch {
            AppLogger.shared.error("Google Drive sign-in failed", error: error)
            errorMessage = ErrorPresentation.message(for: error)
        }
        isAuthenticating = false
    }

    func refreshFolders() async {
        errorMessage = nil
        do {
            let token = try await driveAuthService.validAccessToken()
            driveFolders = try await driveFolderService.listFolders(accessToken: token, query: folderSearchQuery)
            if selectedDriveFolder == nil {
                selectedDriveFolder = driveFolders.first
            }
            AppLogger.shared.info("Loaded \(driveFolders.count) Google Drive folders for query '\(folderSearchQuery)'")
        } catch {
            AppLogger.shared.error("Google Drive folder refresh failed", error: error)
            errorMessage = ErrorPresentation.message(for: error)
        }
    }

    func performScan() {
        guard let selectedDeviceID else {
            errorMessage = SmartScanError.noScannerSelected.localizedDescription
            return
        }

        activeScanTask?.cancel()
        activeScanTask = Task {
            isScanning = true
            errorMessage = nil
            exportResult = nil
            statusMessage = "Scanning..."
            AppLogger.shared.info("Starting direct scan on device \(selectedDeviceID)")

            do {
                let scanJob = try await scannerService.scan(options: scanOptions, deviceId: selectedDeviceID)
                try Task.checkCancellation()

                if let existing = currentScanJob {
                    var pages = existing.pages
                    for var page in scanJob.pages {
                        let newIndex = pages.count + 1
                        page = ScannedPage(index: newIndex, previewImage: page.previewImage, tempImageURL: page.tempImageURL)
                        pages.append(page)
                    }
                    currentScanJob = ScanJob(jobId: existing.jobId, deviceId: existing.deviceId, pages: pages, createdAt: existing.createdAt)
                } else {
                    currentScanJob = scanJob
                }

                statusMessage = "Scanned \(currentScanJob?.pages.count ?? 0) page(s)."
                AppLogger.shared.info("Scan completed with \(scanJob.pages.count) page(s)")
            } catch is CancellationError {
                AppLogger.shared.info("Scan cancelled by user")
                statusMessage = "Scan cancelled."
            } catch {
                AppLogger.shared.error("Scan failed", error: error)
                errorMessage = ErrorPresentation.message(for: error)
                statusMessage = "Scan failed."
            }

            isScanning = false
        }
    }

    func cancelScan() {
        activeScanTask?.cancel()
        activeScanTask = nil
        isScanning = false
        statusMessage = "Scan cancelled."
        AppLogger.shared.info("Scan cancelled by user")
    }

    func exportAndUpload() {
        guard let currentScanJob else {
            errorMessage = SmartScanError.exportFailed("Scan a document before uploading.").localizedDescription
            return
        }

        guard let selectedDriveFolder else {
            errorMessage = SmartScanError.driveFolderNotSelected.localizedDescription
            return
        }

        activeUploadTask?.cancel()
        activeUploadTask = Task {
            isUploading = true
            errorMessage = nil
            statusMessage = "Preparing files..."

            do {
                let export = try exportService.export(
                    scanJob: currentScanJob,
                    as: scanOptions.outputFormat,
                    baseFileName: makeBaseFileName()
                )
                exportResult = export

                let token = try await driveAuthService.validAccessToken()
                try Task.checkCancellation()
                statusMessage = "Uploading to Google Drive..."
                let result = try await uploadService.upload(files: export.fileURLs, to: selectedDriveFolder, accessToken: token)
                exportService.cleanup(files: export.fileURLs)
                statusMessage = "Uploaded \(result.uploadedFileNames.count) file\(result.uploadedFileNames.count == 1 ? "" : "s") to \(selectedDriveFolder.name)."
                AppLogger.shared.info("Uploaded \(result.uploadedFileNames.count) file(s) to Google Drive folder \(selectedDriveFolder.name)")
            } catch is CancellationError {
                AppLogger.shared.info("Upload cancelled by user")
                statusMessage = "Upload cancelled."
            } catch {
                AppLogger.shared.error("Upload failed", error: error)
                errorMessage = ErrorPresentation.message(for: error)
                statusMessage = "Upload failed."
            }

            isUploading = false
        }
    }

    func cancelUpload() {
        activeUploadTask?.cancel()
        activeUploadTask = nil
        isUploading = false
        statusMessage = "Upload cancelled."
        AppLogger.shared.info("Upload cancelled by user")
    }

    func pickLocalFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "Choose a folder to save scanned documents"
        panel.prompt = "Select Folder"

        if panel.runModal() == .OK, let url = panel.url {
            selectedLocalFolder = url
            AppLogger.shared.info("Local save folder set to \(url.path)")
        }
    }

    func saveToLocalFolder() {
        guard let currentScanJob else {
            errorMessage = SmartScanError.exportFailed("Scan a document before saving.").localizedDescription
            return
        }

        guard let folder = selectedLocalFolder else {
            errorMessage = "Choose a destination folder first."
            return
        }

        isSavingLocally = true
        errorMessage = nil
        statusMessage = "Saving files..."

        do {
            let export = try exportService.export(
                scanJob: currentScanJob,
                as: scanOptions.outputFormat,
                baseFileName: makeBaseFileName()
            )
            exportResult = export

            var savedCount = 0
            for fileURL in export.fileURLs {
                let destination = folder.appendingPathComponent(fileURL.lastPathComponent)
                try FileManager.default.copyItem(at: fileURL, to: destination)
                savedCount += 1
            }
            exportService.cleanup(files: export.fileURLs)
            statusMessage = "Saved \(savedCount) file\(savedCount == 1 ? "" : "s") to \(folder.lastPathComponent)."
            AppLogger.shared.info("Saved \(savedCount) file(s) to \(folder.path)")
        } catch {
            AppLogger.shared.error("Local save failed", error: error)
            errorMessage = ErrorPresentation.message(for: error)
            statusMessage = "Save failed."
        }

        isSavingLocally = false
    }

    func clearScan() {
        if let exportResult {
            exportService.cleanup(files: exportResult.fileURLs)
        }
        currentScanJob = nil
        exportResult = nil
        statusMessage = "Ready for the next scan."
    }

    private func makeBaseFileName() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return "smart-scan-\(formatter.string(from: .now))"
    }
}

private final class UnconfiguredDriveAuthService: DriveAuthProviding {
    var authState: DriveAuthState?

    func signIn() async throws -> DriveAuthState {
        throw SmartScanError.configurationMissing("Enter your Google OAuth Client ID in the Google Drive settings.")
    }

    func signOut() throws {}

    func validAccessToken() async throws -> String {
        throw SmartScanError.configurationMissing("Enter your Google OAuth Client ID in the Google Drive settings.")
    }
}
