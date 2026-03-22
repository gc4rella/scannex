import Foundation
import ImageCaptureCore

enum ErrorPresentation {
    static func message(for error: Error) -> String {
        if let smartScanError = error as? SmartScanError,
           let description = smartScanError.errorDescription {
            return description
        }

        let nsError = error as NSError

        if nsError.domain == ICErrorDomain as String {
            switch nsError.code {
            case -9925:
                return "The scanner is already in use by another local app or window. Close any other scanner apps and retry."
            case -9929:
                return "The scanner did not accept the selected source. Try reconnecting the scanner or switching sources."
            case -9931:
                return "The scanner started but failed to complete the scan."
            case -47:
                return "The scanner driver rejected the scan request with a file-busy error. This usually means the scanner source/capability state was invalid or another session still had the device open."
            default:
                return "Scanner error (\(nsError.code)): \(nsError.localizedDescription)"
            }
        }

        if nsError.code == -47 {
            return "The operation failed with macOS file-busy error (-47). Quit any extra Smart Scan windows and retry."
        }

        return nsError.localizedDescription
    }
}
