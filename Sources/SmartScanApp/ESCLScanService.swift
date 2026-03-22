import AppKit
import Foundation

struct ESCLEndpoint: Sendable {
    let host: String
    let port: Int
    let rootPath: String
    let uuid: String

    var baseURL: URL {
        URL(string: "http://\(host):\(port)/\(rootPath)")!
    }
}

/// Scans documents using the eSCL (AirScan) HTTP protocol, bypassing ImageCaptureCore's
/// requestScan() which silently fails on many network scanners.
final class ESCLScanService: @unchecked Sendable {
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 300
        self.session = URLSession(configuration: config)
    }

    func scan(endpoint: ESCLEndpoint, options: ScanOptions) async throws -> [ScannedPage] {
        let xml = buildScanSettingsXML(options: options)
        AppLogger.shared.info("eSCL: Posting scan job to \(endpoint.baseURL.absoluteString)/ScanJobs")
        AppLogger.shared.debug("eSCL: Scan settings XML:\n\(xml)")

        var request = URLRequest(url: endpoint.baseURL.appendingPathComponent("ScanJobs"))
        request.httpMethod = "POST"
        request.setValue("text/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = xml.data(using: .utf8)

        let (_, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw SmartScanError.scanFailed("eSCL: Invalid response from scanner.")
        }

        guard httpResponse.statusCode == 201 else {
            AppLogger.shared.error("eSCL: Scanner rejected scan job with status \(httpResponse.statusCode)")
            throw SmartScanError.scanFailed("Scanner rejected the scan request (HTTP \(httpResponse.statusCode)).")
        }

        guard let location = httpResponse.value(forHTTPHeaderField: "Location"),
              let jobURL = URL(string: location) else {
            AppLogger.shared.error("eSCL: No Location header in 201 response")
            throw SmartScanError.scanFailed("Scanner accepted the scan but did not return a job location.")
        }

        AppLogger.shared.info("eSCL: Scan job created at \(jobURL.absoluteString)")

        // Retrieve scanned pages. For flatbed there's one page.
        // For ADF, keep fetching until 404/410 (no more pages).
        var pages: [ScannedPage] = []
        var pageIndex = 1

        while true {
            let nextDocURL = jobURL.appendingPathComponent("NextDocument")
            AppLogger.shared.debug("eSCL: Fetching page \(pageIndex) from \(nextDocURL.absoluteString)")

            let (data, docResponse) = try await session.data(from: nextDocURL)
            guard let docHttp = docResponse as? HTTPURLResponse else { break }

            if docHttp.statusCode == 404 || docHttp.statusCode == 410 {
                AppLogger.shared.debug("eSCL: No more pages (HTTP \(docHttp.statusCode))")
                break
            }

            guard docHttp.statusCode == 200 else {
                AppLogger.shared.error("eSCL: Unexpected status \(docHttp.statusCode) fetching page \(pageIndex)")
                if pages.isEmpty {
                    throw SmartScanError.scanFailed("Scanner returned HTTP \(docHttp.statusCode) when fetching scanned page.")
                }
                break
            }

            guard !data.isEmpty else {
                AppLogger.shared.error("eSCL: Empty data for page \(pageIndex)")
                break
            }

            AppLogger.shared.info("eSCL: Received page \(pageIndex), size=\(data.count) bytes")

            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("smartscan-escl-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

            let contentType = docHttp.value(forHTTPHeaderField: "Content-Type") ?? "image/jpeg"
            let ext = extensionForContentType(contentType)
            let fileURL = tempDir.appendingPathComponent("page-\(pageIndex).\(ext)")
            try data.write(to: fileURL)

            guard let image = NSImage(data: data) else {
                AppLogger.shared.error("eSCL: Could not decode image data for page \(pageIndex) (contentType=\(contentType))")
                throw SmartScanError.scanFailed("Could not decode scanned page \(pageIndex).")
            }

            pages.append(ScannedPage(index: pageIndex, previewImage: image, tempImageURL: fileURL))
            pageIndex += 1

            if options.source == .flatbed { break }
        }

        // Clean up the scan job
        var deleteRequest = URLRequest(url: jobURL)
        deleteRequest.httpMethod = "DELETE"
        _ = try? await session.data(for: deleteRequest)

        guard !pages.isEmpty else {
            throw SmartScanError.scanFailed("Scanner completed but produced no pages. Verify a document is on the flatbed or in the feeder.")
        }

        AppLogger.shared.info("eSCL: Scan completed with \(pages.count) page(s)")
        return pages
    }

    private func buildScanSettingsXML(options: ScanOptions) -> String {
        let inputSource = options.source == .adf ? "Feeder" : "Platen"
        let colorMode: String = switch options.colorMode {
        case .color: "RGB24"
        case .grayscale: "Grayscale8"
        case .blackAndWhite: "BlackAndWhite1"
        }
        let dpi = options.resolutionDpi
        // A4 dimensions in 300ths of an inch (eSCL standard unit)
        let widthInThreeHundredths = Int(8.27 * Double(dpi))
        let heightInThreeHundredths = Int(11.69 * Double(dpi))

        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <scan:ScanSettings xmlns:scan="http://schemas.hp.com/imaging/escl/2011/05/03" xmlns:pwg="http://www.pwg.org/schemas/2010/12/sm">
            <pwg:Version>2.0</pwg:Version>
            <scan:Intent>Document</scan:Intent>
            <pwg:ScanRegions>
                <pwg:ScanRegion>
                    <pwg:Height>\(heightInThreeHundredths)</pwg:Height>
                    <pwg:Width>\(widthInThreeHundredths)</pwg:Width>
                    <pwg:XOffset>0</pwg:XOffset>
                    <pwg:YOffset>0</pwg:YOffset>
                    <pwg:ContentRegionUnits>escl:ThreeHundredthsOfInches</pwg:ContentRegionUnits>
                </pwg:ScanRegion>
            </pwg:ScanRegions>
            <pwg:InputSource>\(inputSource)</pwg:InputSource>
            <scan:ColorMode>\(colorMode)</scan:ColorMode>
            <scan:XResolution>\(dpi)</scan:XResolution>
            <scan:YResolution>\(dpi)</scan:YResolution>
            <pwg:DocumentFormat>image/jpeg</pwg:DocumentFormat>
        </scan:ScanSettings>
        """
    }

    private func extensionForContentType(_ contentType: String) -> String {
        if contentType.contains("pdf") { return "pdf" }
        if contentType.contains("png") { return "png" }
        if contentType.contains("tiff") { return "tiff" }
        return "jpg"
    }
}

/// Discovers eSCL scanner endpoints on the local network via Bonjour.
final class ESCLEndpointResolver: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
    private var browser = NetServiceBrowser()
    private var services: [NetService] = []
    private(set) var endpoints: [String: ESCLEndpoint] = [:]

    func start() {
        browser.delegate = self
        browser.searchForServices(ofType: "_uscan._tcp.", inDomain: "local.")
        AppLogger.shared.info("eSCL endpoint resolver started")
    }

    func stop() {
        browser.stop()
        services.removeAll()
    }

    func endpoint(forUUID uuid: String) -> ESCLEndpoint? {
        endpoints[uuid.uppercased()]
    }

    // MARK: - NetServiceBrowserDelegate

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        AppLogger.shared.debug("eSCL: Found Bonjour service '\(service.name)' — resolving…")
        services.append(service)
        service.delegate = self
        service.resolve(withTimeout: 10.0)
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
        AppLogger.shared.error("eSCL: NetServiceBrowser failed to search: \(errorDict)")
    }

    // MARK: - NetServiceDelegate

    func netServiceDidResolveAddress(_ sender: NetService) {
        guard let hostName = sender.hostName else {
            AppLogger.shared.debug("eSCL: Resolved '\(sender.name)' but no hostname available")
            return
        }
        let port = sender.port

        guard let txtData = sender.txtRecordData() else {
            AppLogger.shared.debug("eSCL: Resolved '\(sender.name)' but no TXT record")
            return
        }

        let dict = NetService.dictionary(fromTXTRecord: txtData)

        guard let uuidData = dict["UUID"],
              let uuid = String(data: uuidData, encoding: .utf8), !uuid.isEmpty else {
            AppLogger.shared.debug("eSCL: Resolved '\(sender.name)' but no UUID in TXT record")
            return
        }

        let rs: String
        if let rsData = dict["rs"], let rsStr = String(data: rsData, encoding: .utf8), !rsStr.isEmpty {
            rs = rsStr
        } else {
            rs = "eSCL"
        }

        let endpoint = ESCLEndpoint(host: hostName, port: port, rootPath: rs, uuid: uuid.uppercased())
        endpoints[uuid.uppercased()] = endpoint
        AppLogger.shared.info("eSCL: Resolved endpoint '\(sender.name)' → \(hostName):\(port)/\(rs) uuid=\(uuid.uppercased())")
    }

    func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
        AppLogger.shared.error("eSCL: Failed to resolve '\(sender.name)': \(errorDict)")
    }
}
