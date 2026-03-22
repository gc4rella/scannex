import AppKit
import Foundation
import ImageCaptureCore
import UniformTypeIdentifiers

@MainActor
final class ImageCaptureScannerService: NSObject, ScannerService {
    var onDevicesChanged: (([ScannerDeviceSummary]) -> Void)?

    private let browser = ICDeviceBrowser()
    private var scannersByID: [String: ICScannerDevice] = [:]
    private var summariesByID: [String: ScannerDeviceSummary] = [:]
    private var probeStates: [String: CapabilityProbeState] = [:]
    private var openSessionContinuations: [String: CheckedContinuation<Void, Error>] = [:]
    private var selectContinuations: [String: CheckedContinuation<Void, Error>] = [:]
    private var scanContinuations: [String: CheckedContinuation<ScanJob, Error>] = [:]
    private var scanBuffers: [String: ScanBuffer] = [:]
    private var delayedCapabilityRefreshScheduled: Set<String> = []
    private let esclResolver = ESCLEndpointResolver()
    private let esclScanService = ESCLScanService()

    override init() {
        super.init()
        browser.delegate = self
        browser.browsedDeviceTypeMask = ICDeviceTypeMask(rawValue: ICDeviceTypeMask.scanner.rawValue | ICDeviceLocationTypeMask.local.rawValue | ICDeviceLocationTypeMask.bonjour.rawValue) ?? .scanner
    }

    var deviceSummaries: [ScannerDeviceSummary] {
        summariesByID.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func startDiscovery() {
        AppLogger.shared.info("ICDeviceBrowser.start()")
        browser.start()
        esclResolver.start()
    }

    func stopDiscovery() {
        AppLogger.shared.info("ICDeviceBrowser.stop()")
        browser.stop()
        esclResolver.stop()
    }

    func scannerDevice(for deviceId: String) -> ICScannerDevice? {
        scannersByID[deviceId]
    }

    func scan(options: ScanOptions, deviceId: String) async throws -> ScanJob {
        guard let scanner = scannersByID[deviceId] else {
            throw SmartScanError.noScannerSelected
        }

        // Use eSCL (HTTP-based) scanning for network scanners. ICScannerDevice.requestScan()
        // silently fails on many Bonjour/eSCL scanners (completes instantly with no output).
        let scannerUUID = key(for: scanner)
        var esclEndpoint = esclResolver.endpoint(forUUID: scannerUUID)

        // Wait for Bonjour resolution if endpoint isn't available yet (first scan after launch)
        if esclEndpoint == nil {
            AppLogger.shared.debug("eSCL endpoint not yet resolved for '\(scanner.name ?? "Unknown")', waiting...")
            for _ in 0..<10 {
                try await Task.sleep(nanoseconds: 500_000_000) // 0.5s
                esclEndpoint = esclResolver.endpoint(forUUID: scannerUUID)
                if esclEndpoint != nil { break }
            }
        }

        if let esclEndpoint {
            AppLogger.shared.info("Using eSCL scan for '\(scanner.name ?? "Unknown")' via \(esclEndpoint.host):\(esclEndpoint.port)")
            let pages = try await esclScanService.scan(endpoint: esclEndpoint, options: options)
            return ScanJob(deviceId: deviceId, pages: pages)
        }

        // Fall back to ImageCaptureCore for USB or non-eSCL scanners.
        AppLogger.shared.info("No eSCL endpoint for '\(scanner.name ?? "Unknown")', using ImageCaptureCore")
        return try await scanViaImageCaptureCore(scanner: scanner, options: options, deviceId: deviceId)
    }

    private func scanViaImageCaptureCore(scanner: ICScannerDevice, options: ScanOptions, deviceId: String) async throws -> ScanJob {
        try await ensureSessionOpen(for: scanner)
        try await selectFunctionalUnit(for: scanner, source: options.source)

        let functionalUnit = scanner.selectedFunctionalUnit
        guard functionalUnit.type == expectedFunctionalUnitType(for: options.source) else {
            throw SmartScanError.scannerUnavailable("The selected source is not available on this scanner.")
        }

        ScannerCapabilityMapper.apply(options: options, to: functionalUnit)
        AppLogger.shared.debug("IC scan geometry | resolution=\(functionalUnit.resolution) scanArea=\(NSStringFromRect(functionalUnit.scanArea))")

        let workingDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("smartscan-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workingDirectory, withIntermediateDirectories: true)

        scanner.transferMode = .fileBased
        scanner.downloadsDirectory = workingDirectory
        scanner.documentName = "scan-\(UUID().uuidString)"
        scanner.documentUTI = UTType.tiff.identifier

        let scanKey = key(for: scanner)
        scanBuffers[scanKey] = ScanBuffer(deviceId: deviceId, workingDirectory: workingDirectory)
        AppLogger.shared.info("Requesting IC scan | scanner=\(scanner.name ?? "Unknown") source=\(options.source.rawValue)")

        return try await withCheckedThrowingContinuation { continuation in
            scanContinuations[scanKey] = continuation
            scanner.requestScan()
        }
    }

    private func expectedFunctionalUnitType(for source: ScanSource) -> ICScannerFunctionalUnitType {
        switch source {
        case .adf: .documentFeeder
        case .flatbed: .flatbed
        }
    }

    private func ensureSessionOpen(for scanner: ICScannerDevice) async throws {
        guard !scanner.hasOpenSession else { return }

        AppLogger.shared.debug("Opening session for scanner '\(scanner.name ?? "Unknown")'")
        try await withCheckedThrowingContinuation { continuation in
            openSessionContinuations[key(for: scanner)] = continuation
            scanner.requestOpenSession()
        }
    }

    private func selectFunctionalUnit(for scanner: ICScannerDevice, source: ScanSource) async throws {
        let target = expectedFunctionalUnitType(for: source)
        guard scanner.availableFunctionalUnitTypes.contains(where: { $0.intValue == target.rawValue }) else {
            AppLogger.shared.error("Requested source \(source.rawValue) is unavailable | availableTypes=\(scanner.availableFunctionalUnitTypes.map(\.intValue)) selectedType=\(scanner.selectedFunctionalUnit.type.rawValue)")
            throw SmartScanError.scannerUnavailable("This scanner does not support \(source.title).")
        }

        if scanner.selectedFunctionalUnit.type == target {
            AppLogger.shared.debug("Selected functional unit already matches target \(target.rawValue)")
            return
        }

        try await withCheckedThrowingContinuation { continuation in
            selectContinuations[key(for: scanner)] = continuation
            AppLogger.shared.debug("Selecting functional unit \(target.rawValue) for scanner '\(scanner.name ?? "Unknown")'")
            scanner.requestSelect(target)
        }
    }

    private func key(for scanner: ICScannerDevice) -> String {
        scanner.uuidString ?? ObjectIdentifier(scanner).debugDescription
    }

    private func publishDevices() {
        onDevicesChanged?(deviceSummaries)
    }

    private func updateSummary(for scanner: ICScannerDevice) {
        let scanKey = key(for: scanner)
        let selectedFallback = selectedFunctionalUnitCapability(for: scanner)
        let capabilities = mergedCapabilities(
            probeStates[scanKey]?.collectedCapabilities ?? [],
            fallback: selectedFallback
        )
        summariesByID[scanKey] = ScannerCapabilityMapper.summary(for: scanner, capabilities: capabilities)
        if let summary = summariesByID[scanKey] {
            AppLogger.shared.info("Updated scanner summary | name=\(summary.name) adf=\(summary.supportsAdf) flatbed=\(summary.supportsFlatbed) duplex=\(summary.supportsDuplex) resolutions=\(summary.resolutions) pageSizes=\(summary.pageSizes.map(\.title))")
        }
        publishDevices()
    }

    private func beginCapabilityProbe(for scanner: ICScannerDevice) {
        let types = scanner.availableFunctionalUnitTypes
            .compactMap { ICScannerFunctionalUnitType(rawValue: UInt($0.intValue)) }
            .filter { $0 == .documentFeeder || $0 == .flatbed }

        guard !types.isEmpty else {
            AppLogger.shared.debug("No explicit functional units reported yet for '\(scanner.name ?? "Unknown")'; falling back to selectedFunctionalUnit=\(scanner.selectedFunctionalUnit.type.rawValue)")
            updateSummary(for: scanner)
            scheduleDelayedCapabilityRefresh(for: scanner)
            return
        }

        let scanKey = key(for: scanner)
        probeStates[scanKey] = CapabilityProbeState(pendingTypes: types, collectedCapabilities: [])
        AppLogger.shared.debug("Beginning capability probe for '\(scanner.name ?? "Unknown")' with types \(types.map(\.rawValue))")
        requestNextProbe(for: scanner)
    }

    private func requestNextProbe(for scanner: ICScannerDevice) {
        let scanKey = key(for: scanner)
        guard var state = probeStates[scanKey] else { return }

        guard !state.pendingTypes.isEmpty else {
            probeStates[scanKey] = state
            updateSummary(for: scanner)
            return
        }

        let next = state.pendingTypes.removeFirst()
        state.activeType = next
        probeStates[scanKey] = state
        AppLogger.shared.debug("Requesting capability probe select for functional unit \(next.rawValue) on '\(scanner.name ?? "Unknown")'")
        scanner.requestSelect(next)
    }

    private func selectedFunctionalUnitCapability(for scanner: ICScannerDevice) -> FunctionalUnitCapabilities? {
        let selected = scanner.selectedFunctionalUnit
        guard selected.type == .documentFeeder || selected.type == .flatbed else {
            return nil
        }
        return ScannerCapabilityMapper.capabilities(for: selected)
    }

    private func mergedCapabilities(_ probed: [FunctionalUnitCapabilities], fallback: FunctionalUnitCapabilities?) -> [FunctionalUnitCapabilities] {
        guard let fallback else { return probed }
        if probed.contains(where: { $0.type == fallback.type }) {
            return probed
        }
        return probed + [fallback]
    }

    private func scheduleDelayedCapabilityRefresh(for scanner: ICScannerDevice) {
        let scanKey = key(for: scanner)
        guard !delayedCapabilityRefreshScheduled.contains(scanKey) else { return }
        delayedCapabilityRefreshScheduled.insert(scanKey)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self else { return }
            self.delayedCapabilityRefreshScheduled.remove(scanKey)
            AppLogger.shared.debug("Running delayed capability refresh for '\(scanner.name ?? "Unknown")' | availableTypes=\(scanner.availableFunctionalUnitTypes.map(\.intValue)) selectedType=\(scanner.selectedFunctionalUnit.type.rawValue)")
            self.updateSummary(for: scanner)
        }
    }
}

private struct CapabilityProbeState {
    var pendingTypes: [ICScannerFunctionalUnitType]
    var collectedCapabilities: [FunctionalUnitCapabilities]
    var activeType: ICScannerFunctionalUnitType?
}

private struct ScanBuffer {
    let deviceId: String
    let workingDirectory: URL
    var scannedURLs: [URL] = []
}

extension ImageCaptureScannerService: @preconcurrency ICDeviceBrowserDelegate {
    func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) {
        guard let scanner = device as? ICScannerDevice else { return }

        let deviceKey = key(for: scanner)
        scannersByID[deviceKey] = scanner
        scanner.delegate = self
        AppLogger.shared.info("Discovered scanner '\(scanner.name ?? "Unknown")' uuid=\(deviceKey) availableTypes=\(scanner.availableFunctionalUnitTypes.map(\.intValue)) selectedType=\(scanner.selectedFunctionalUnit.type.rawValue)")
        summariesByID[deviceKey] = ScannerDeviceSummary(
            id: deviceKey,
            name: scanner.name ?? "Unknown Scanner",
            supportsAdf: scanner.availableFunctionalUnitTypes.contains { $0.intValue == ICScannerFunctionalUnitType.documentFeeder.rawValue },
            supportsFlatbed: scanner.availableFunctionalUnitTypes.contains { $0.intValue == ICScannerFunctionalUnitType.flatbed.rawValue },
            supportsDuplex: false,
            resolutions: [150, 300],
            colorModes: [.color, .grayscale, .blackAndWhite],
            pageSizes: []
        )
        publishDevices()
        scanner.requestOpenSession()
    }

    func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) {
        guard let scanner = device as? ICScannerDevice else { return }
        let deviceKey = key(for: scanner)
        AppLogger.shared.info("Scanner removed '\(scanner.name ?? "Unknown")'")
        scannersByID.removeValue(forKey: deviceKey)
        summariesByID.removeValue(forKey: deviceKey)
        probeStates.removeValue(forKey: deviceKey)
        publishDevices()
    }
}

extension ImageCaptureScannerService: @preconcurrency ICDeviceDelegate, @preconcurrency ICScannerDeviceDelegate {
    func didRemove(_ device: ICDevice) {
        if let scanner = device as? ICScannerDevice {
            let deviceKey = key(for: scanner)
            AppLogger.shared.info("Scanner delegate removal for '\(scanner.name ?? "Unknown")'")
            scannersByID.removeValue(forKey: deviceKey)
            summariesByID.removeValue(forKey: deviceKey)
            probeStates.removeValue(forKey: deviceKey)
            publishDevices()
        }
    }

    func device(_ device: ICDevice, didOpenSessionWithError error: Error?) {
        guard let scanner = device as? ICScannerDevice else { return }
        let deviceKey = key(for: scanner)

        if let error {
            AppLogger.shared.error("Failed to open scanner session for '\(scanner.name ?? "Unknown")'", error: error)
            openSessionContinuations.removeValue(forKey: deviceKey)?.resume(throwing: SmartScanError.scannerUnavailable(error.localizedDescription))
            updateSummary(for: scanner)
            return
        }

        AppLogger.shared.info("Opened scanner session for '\(scanner.name ?? "Unknown")' | availableTypes=\(scanner.availableFunctionalUnitTypes.map(\.intValue)) selectedType=\(scanner.selectedFunctionalUnit.type.rawValue)")
        openSessionContinuations.removeValue(forKey: deviceKey)?.resume()
        beginCapabilityProbe(for: scanner)
    }

    func device(_ device: ICDevice, didCloseSessionWithError error: Error?) {}

    func device(_ device: ICDevice, didEncounterError error: Error?) {
        guard let scanner = device as? ICScannerDevice else { return }
        let deviceKey = key(for: scanner)

        if let error {
            AppLogger.shared.error("Scanner encountered runtime error for '\(scanner.name ?? "Unknown")'", error: error)
            if let continuation = scanContinuations.removeValue(forKey: deviceKey) {
                scanBuffers.removeValue(forKey: deviceKey)
                continuation.resume(throwing: SmartScanError.scanFailed(error.localizedDescription))
            }
        }
    }

    func device(_ device: ICDevice, didReceiveStatusInformation status: [ICDeviceStatus: Any]) {
        guard let scanner = device as? ICScannerDevice else { return }
        if let summary = summariesByID[key(for: scanner)],
           !summary.supportsAdf && !summary.supportsFlatbed {
            AppLogger.shared.debug("Received scanner status while capabilities unresolved for '\(scanner.name ?? "Unknown")': \(status)")
            updateSummary(for: scanner)
        }
    }

    func scannerDevice(_ scanner: ICScannerDevice, didSelect functionalUnit: ICScannerFunctionalUnit, error: Error?) {
        let scanKey = key(for: scanner)

        if let error {
            AppLogger.shared.error("Functional unit selection failed for '\(scanner.name ?? "Unknown")' unit=\(functionalUnit.type.rawValue)", error: error)
            if let continuation = selectContinuations.removeValue(forKey: scanKey) {
                continuation.resume(throwing: SmartScanError.scannerUnavailable(error.localizedDescription))
            }
            probeStates.removeValue(forKey: scanKey)
            updateSummary(for: scanner)
            return
        }

        AppLogger.shared.debug("Selected functional unit \(functionalUnit.type.rawValue) for '\(scanner.name ?? "Unknown")' | resolutions=\(Array(functionalUnit.supportedResolutions))")

        if let continuation = selectContinuations.removeValue(forKey: scanKey) {
            continuation.resume()
            return
        }

        guard var state = probeStates[scanKey], state.activeType == functionalUnit.type else {
            return
        }

        state.collectedCapabilities.append(ScannerCapabilityMapper.capabilities(for: functionalUnit))
        state.activeType = nil
        probeStates[scanKey] = state
        requestNextProbe(for: scanner)
    }

    func scannerDevice(_ scanner: ICScannerDevice, didScanTo url: URL) {
        let scanKey = key(for: scanner)
        AppLogger.shared.info("Scanner produced page at \(url.path)")
        scanBuffers[scanKey]?.scannedURLs.append(url)
    }

    func scannerDevice(_ scanner: ICScannerDevice, didCompleteScanWithError error: Error?) {
        let scanKey = key(for: scanner)

        // Log every completion callback even if we aren't tracking a scan (helps diagnose spurious completions).
        AppLogger.shared.debug("didCompleteScanWithError called for '\(scanner.name ?? "Unknown")' | error=\(String(describing: error)) hasContinuation=\(scanContinuations[scanKey] != nil) hasBuffer=\(scanBuffers[scanKey] != nil)")

        guard let continuation = scanContinuations.removeValue(forKey: scanKey),
              let buffer = scanBuffers.removeValue(forKey: scanKey) else {
            AppLogger.shared.debug("Ignoring spurious didCompleteScanWithError (no active scan continuation)")
            return
        }

        if let error {
            AppLogger.shared.error("Scanner completed with error for '\(scanner.name ?? "Unknown")'", error: error)
            continuation.resume(throwing: SmartScanError.scanFailed(error.localizedDescription))
            return
        }

        do {
            let outputURLs = try resolvedOutputURLs(from: buffer)
            let pages = try outputURLs.enumerated().map { index, url in
                guard let image = NSImage(contentsOf: url) else {
                    throw SmartScanError.scanFailed("The scanned image could not be opened.")
                }
                return ScannedPage(index: index + 1, previewImage: image, tempImageURL: url)
            }

            AppLogger.shared.info("Scanner completed successfully with \(pages.count) file(s)")
            continuation.resume(returning: ScanJob(deviceId: buffer.deviceId, pages: pages))
        } catch {
            AppLogger.shared.error("Failed to assemble scanned pages", error: error)
            continuation.resume(throwing: error)
        }
    }

    private func resolvedOutputURLs(from buffer: ScanBuffer) throws -> [URL] {
        if !buffer.scannedURLs.isEmpty {
            return buffer.scannedURLs
        }

        let diskURLs = try FileManager.default.contentsOfDirectory(
            at: buffer.workingDirectory,
            includingPropertiesForKeys: nil
        )
            .filter { !$0.hasDirectoryPath }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        AppLogger.shared.debug("Scan completed with no callback URLs; directory contents=\(diskURLs.map(\.lastPathComponent))")

        guard !diskURLs.isEmpty else {
            throw SmartScanError.scanFailed("The scanner completed without producing any image files. Verify that a page is on the flatbed or in the feeder, then retry.")
        }

        return diskURLs
    }
}
