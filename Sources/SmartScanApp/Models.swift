import AppKit
import Foundation
import ImageCaptureCore

enum ScanSource: String, CaseIterable, Identifiable, Codable {
    case adf
    case flatbed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .adf: "ADF"
        case .flatbed: "Flatbed"
        }
    }
}

enum ScanColorMode: String, CaseIterable, Identifiable, Codable {
    case blackAndWhite
    case grayscale
    case color

    var id: String { rawValue }

    var title: String {
        switch self {
        case .blackAndWhite: "Black & White"
        case .grayscale: "Grayscale"
        case .color: "Color"
        }
    }
}

enum ExportFormat: String, CaseIterable, Identifiable, Codable {
    case pdf
    case png

    var id: String { rawValue }

    var title: String { rawValue.uppercased() }
}

struct ScannerDeviceSummary: Identifiable, Equatable {
    let id: String
    let name: String
    let supportsAdf: Bool
    let supportsFlatbed: Bool
    let supportsDuplex: Bool
    let resolutions: [Int]
    let colorModes: [ScanColorMode]
    let pageSizes: [ScannerPageSize]
}

struct ScannerPageSize: Identifiable, Equatable, Codable {
    let id: String
    let title: String
    let documentTypeRawValue: UInt
}

struct ScanOptions: Equatable, Codable {
    var source: ScanSource
    var duplex: Bool
    var colorMode: ScanColorMode
    var resolutionDpi: Int
    var pageSize: ScannerPageSize?
    var outputFormat: ExportFormat
}

struct ScannedPage: Identifiable, Equatable, @unchecked Sendable {
    let id: UUID
    let index: Int
    let previewImage: NSImage
    let tempImageURL: URL

    init(index: Int, previewImage: NSImage, tempImageURL: URL) {
        self.id = UUID()
        self.index = index
        self.previewImage = previewImage
        self.tempImageURL = tempImageURL
    }
}

struct ScanJob: Identifiable, Equatable, @unchecked Sendable {
    let id: UUID
    let jobId: UUID
    let deviceId: String
    let pages: [ScannedPage]
    let createdAt: Date

    init(jobId: UUID = UUID(), deviceId: String, pages: [ScannedPage], createdAt: Date = .now) {
        self.id = jobId
        self.jobId = jobId
        self.deviceId = deviceId
        self.pages = pages
        self.createdAt = createdAt
    }
}

struct ExportResult: Equatable {
    let format: ExportFormat
    let fileURLs: [URL]
    let displayNameBase: String
}

struct DriveFolder: Identifiable, Equatable {
    let id: String
    let name: String
    let pathHint: String
}

struct UploadResult: Equatable {
    let uploadedFileIds: [String]
    let uploadedFileNames: [String]
    let folderId: String
}

struct DriveAuthState: Equatable, Sendable, Codable {
    let accessToken: String
    let refreshToken: String
    let expiry: Date

    var isExpired: Bool { expiry <= Date().addingTimeInterval(30) }
}

enum SmartScanError: LocalizedError, Equatable {
    case noScannerSelected
    case scannerUnavailable(String)
    case scanFailed(String)
    case exportFailed(String)
    case driveNotAuthenticated
    case driveFolderNotSelected
    case uploadFailed(String)
    case configurationMissing(String)

    var errorDescription: String? {
        switch self {
        case .noScannerSelected:
            "Select a scanner first."
        case let .scannerUnavailable(message):
            message
        case let .scanFailed(message):
            message
        case let .exportFailed(message):
            message
        case .driveNotAuthenticated:
            "Connect a Google account before uploading."
        case .driveFolderNotSelected:
            "Choose a Google Drive folder before uploading."
        case let .uploadFailed(message):
            message
        case let .configurationMissing(message):
            message
        }
    }
}

extension ICScannerDocumentType {
    var displayTitle: String {
        switch rawValue {
        case 0: "Default"
        case 1: "A4"
        case 2: "B5"
        case 3: "US Letter"
        case 4: "US Legal"
        case 5: "A5"
        case 6: "ISO B4"
        case 7: "ISO B6"
        case 9: "US Ledger"
        case 10: "US Executive"
        case 11: "A3"
        case 12: "ISO B3"
        case 13: "A6"
        case 53: "Business Card"
        default: "Document \(rawValue)"
        }
    }
}
