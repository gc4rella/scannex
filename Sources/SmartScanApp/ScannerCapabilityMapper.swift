import Foundation
import ImageCaptureCore

enum ScannerCapabilityMapper {
    static func summary(for scanner: ICScannerDevice, capabilities: [FunctionalUnitCapabilities]) -> ScannerDeviceSummary {
        summary(
            deviceID: scanner.uuidString ?? UUID().uuidString,
            name: scanner.name ?? "Unknown Scanner",
            availableFunctionalUnitTypes: scanner.availableFunctionalUnitTypes.compactMap { ICScannerFunctionalUnitType(rawValue: UInt($0.intValue)) },
            capabilities: capabilities
        )
    }

    static func summary(
        deviceID: String,
        name: String,
        availableFunctionalUnitTypes: [ICScannerFunctionalUnitType],
        capabilities: [FunctionalUnitCapabilities]
    ) -> ScannerDeviceSummary {
        let supportsAdf = capabilities.contains { $0.type == .documentFeeder }
            || availableFunctionalUnitTypes.contains(.documentFeeder)
        let supportsFlatbed = capabilities.contains { $0.type == .flatbed }
            || availableFunctionalUnitTypes.contains(.flatbed)
        let supportsDuplex = capabilities.contains { $0.supportsDuplex }
        let resolutions = Set(capabilities.flatMap(\.resolutions)).sorted()
        let colorModes = capabilities.flatMap(\.colorModes).reduce(into: [ScanColorMode]()) { partialResult, mode in
            if !partialResult.contains(mode) {
                partialResult.append(mode)
            }
        }
        let pageSizes = capabilities.flatMap(\.pageSizes).reduce(into: [ScannerPageSize]()) { partialResult, pageSize in
            if !partialResult.contains(pageSize) {
                partialResult.append(pageSize)
            }
        }.sorted { $0.title < $1.title }

        return ScannerDeviceSummary(
            id: deviceID,
            name: name,
            supportsAdf: supportsAdf,
            supportsFlatbed: supportsFlatbed,
            supportsDuplex: supportsDuplex,
            resolutions: resolutions.isEmpty ? [150, 300] : resolutions,
            colorModes: colorModes.isEmpty ? [.color, .grayscale, .blackAndWhite] : colorModes,
            pageSizes: pageSizes
        )
    }

    static func capabilities(for functionalUnit: ICScannerFunctionalUnit) -> FunctionalUnitCapabilities {
        FunctionalUnitCapabilities(
            type: functionalUnit.type,
            resolutions: functionalUnit.supportedResolutions.compactMap { Int($0) }.sorted(),
            colorModes: colorModes(for: functionalUnit),
            pageSizes: supportedPageSizes(for: functionalUnit),
            supportsDuplex: (functionalUnit as? ICScannerFunctionalUnitDocumentFeeder)?.supportsDuplexScanning ?? false
        )
    }

    static func selectBestFunctionalUnit(in scanner: ICScannerDevice, source: ScanSource) -> ICScannerFunctionalUnit? {
        let targetType: ICScannerFunctionalUnitType = switch source {
        case .adf: .documentFeeder
        case .flatbed: .flatbed
        }

        return functionalUnit(for: scanner, type: targetType)
    }

    static func apply(options: ScanOptions, to functionalUnit: ICScannerFunctionalUnit) {
        if functionalUnit.supportedResolutions.contains(options.resolutionDpi) {
            functionalUnit.resolution = options.resolutionDpi
        } else if let fallback = functionalUnit.preferredResolutions.first ?? functionalUnit.supportedResolutions.first {
            functionalUnit.resolution = fallback
        }

        if functionalUnit.supportedScaleFactors.contains(100) {
            functionalUnit.scaleFactor = 100
        }

        functionalUnit.pixelDataType = switch options.colorMode {
        case .blackAndWhite: .BW
        case .grayscale: .gray
        case .color: .RGB
        }

        if let pageSize = options.pageSize {
            let documentType = ICScannerDocumentType(rawValue: pageSize.documentTypeRawValue) ?? .typeDefault
            if let flatbed = functionalUnit as? ICScannerFunctionalUnitFlatbed,
               flatbed.supportedDocumentTypes.contains(Int(documentType.rawValue)) {
                flatbed.documentType = documentType
            } else if let feeder = functionalUnit as? ICScannerFunctionalUnitDocumentFeeder,
                      feeder.supportedDocumentTypes.contains(Int(documentType.rawValue)) {
                feeder.documentType = documentType
            }
        }

        if let feeder = functionalUnit as? ICScannerFunctionalUnitDocumentFeeder {
            feeder.duplexScanningEnabled = feeder.supportsDuplexScanning && options.duplex
        }

        let targetSize = scanSize(for: functionalUnit)
        if targetSize.width > 0, targetSize.height > 0 {
            functionalUnit.scanArea = CGRect(origin: .zero, size: targetSize)
        }
    }

    private static func functionalUnit(for scanner: ICScannerDevice, type: ICScannerFunctionalUnitType) -> ICScannerFunctionalUnit? {
        guard scanner.selectedFunctionalUnit.type == type else {
            return nil
        }

        return scanner.selectedFunctionalUnit
    }

    private static func colorModes(for functionalUnit: ICScannerFunctionalUnit) -> [ScanColorMode] {
        var supported: [ScanColorMode] = []
        supported.append(.blackAndWhite)
        supported.append(.grayscale)
        supported.append(.color)
        return supported
    }

    private static func supportedPageSizes(for functionalUnit: ICScannerFunctionalUnit) -> [ScannerPageSize] {
        let types: IndexSet?
        if let flatbed = functionalUnit as? ICScannerFunctionalUnitFlatbed {
            types = flatbed.supportedDocumentTypes
        } else if let feeder = functionalUnit as? ICScannerFunctionalUnitDocumentFeeder {
            types = feeder.supportedDocumentTypes
        } else {
            types = nil
        }

        guard let types else { return [] }

        return types.compactMap { rawValue in
            let raw = UInt(rawValue)
            let documentType = ICScannerDocumentType(rawValue: raw) ?? .typeDefault
            return ScannerPageSize(
                id: "doc-\(raw)",
                title: documentType.displayTitle,
                documentTypeRawValue: raw
            )
        }
    }

    private static func scanSize(for functionalUnit: ICScannerFunctionalUnit) -> CGSize {
        if let flatbed = functionalUnit as? ICScannerFunctionalUnitFlatbed,
           flatbed.documentSize.width > 0,
           flatbed.documentSize.height > 0 {
            return flatbed.documentSize
        }

        if let feeder = functionalUnit as? ICScannerFunctionalUnitDocumentFeeder,
           feeder.documentSize.width > 0,
           feeder.documentSize.height > 0 {
            return feeder.documentSize
        }

        return functionalUnit.physicalSize
    }
}
