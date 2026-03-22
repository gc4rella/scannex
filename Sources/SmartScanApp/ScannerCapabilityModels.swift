import Foundation
import ImageCaptureCore

struct FunctionalUnitCapabilities: Equatable {
    let type: ICScannerFunctionalUnitType
    let resolutions: [Int]
    let colorModes: [ScanColorMode]
    let pageSizes: [ScannerPageSize]
    let supportsDuplex: Bool
}
