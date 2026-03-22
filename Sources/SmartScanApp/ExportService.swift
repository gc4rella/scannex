import AppKit
import Foundation
import PDFKit
import UniformTypeIdentifiers

struct ExportService: ExportServiceProtocol {
    func export(scanJob: ScanJob, as format: ExportFormat, baseFileName: String) throws -> ExportResult {
        guard !scanJob.pages.isEmpty else {
            throw SmartScanError.exportFailed("There are no scanned pages to export.")
        }

        let exportDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("smartscan-export-\(scanJob.jobId.uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: exportDirectory, withIntermediateDirectories: true)

        switch format {
        case .pdf:
            let fileURL = exportDirectory.appendingPathComponent("\(baseFileName).pdf")
            try exportPDF(scanJob: scanJob, to: fileURL)
            return ExportResult(format: .pdf, fileURLs: [fileURL], displayNameBase: baseFileName)
        case .png:
            let urls = try exportPNGs(scanJob: scanJob, baseFileName: baseFileName, directory: exportDirectory)
            return ExportResult(format: .png, fileURLs: urls, displayNameBase: baseFileName)
        }
    }

    func cleanup(files: [URL]) {
        let fileManager = FileManager.default
        for file in files {
            try? fileManager.removeItem(at: file)
        }
        let directories = Set(files.map { $0.deletingLastPathComponent() })
        for directory in directories {
            try? fileManager.removeItem(at: directory)
        }
    }

    private func exportPDF(scanJob: ScanJob, to fileURL: URL) throws {
        let document = PDFDocument()

        for (index, page) in scanJob.pages.enumerated() {
            guard let tiffData = page.previewImage.tiffRepresentation,
                  let bitmap = NSBitmapImageRep(data: tiffData),
                  let cgImage = bitmap.cgImage else {
                throw SmartScanError.exportFailed("Page \(index + 1) could not be converted to PDF.")
            }

            let pdfPage = PDFPage(image: NSImage(cgImage: cgImage, size: page.previewImage.size))
            guard let pdfPage else {
                throw SmartScanError.exportFailed("Page \(index + 1) could not be added to the PDF.")
            }
            document.insert(pdfPage, at: index)
        }

        guard document.write(to: fileURL) else {
            throw SmartScanError.exportFailed("The PDF file could not be written.")
        }
    }

    private func exportPNGs(scanJob: ScanJob, baseFileName: String, directory: URL) throws -> [URL] {
        try scanJob.pages.map { page in
            let fileURL = directory.appendingPathComponent("\(baseFileName)-page-\(page.index).png")
            let sourceData = try Data(contentsOf: page.tempImageURL)

            if page.tempImageURL.pathExtension.lowercased() == UTType.png.preferredFilenameExtension {
                try sourceData.write(to: fileURL)
            } else if let tiffData = page.previewImage.tiffRepresentation,
                      let bitmap = NSBitmapImageRep(data: tiffData),
                      let pngData = bitmap.representation(using: .png, properties: [:]) {
                try pngData.write(to: fileURL)
            } else {
                throw SmartScanError.exportFailed("Page \(page.index) could not be exported as PNG.")
            }

            return fileURL
        }
    }
}
