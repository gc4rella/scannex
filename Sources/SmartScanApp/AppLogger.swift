import Foundation
import OSLog

final class AppLogger: @unchecked Sendable {
    static let shared = AppLogger()

    private let logger = Logger(subsystem: "com.smartscan.app", category: "runtime")
    private let queue = DispatchQueue(label: "com.smartscan.logger")
    private let fileURL: URL

    private init() {
        let logsDirectory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/SmartScan", isDirectory: true)
        try? FileManager.default.createDirectory(at: logsDirectory, withIntermediateDirectories: true)
        fileURL = logsDirectory.appendingPathComponent("smartscan.log")
    }

    func info(_ message: String) {
        logger.info("\(message, privacy: .public)")
        append("INFO", message)
    }

    func debug(_ message: String) {
        logger.debug("\(message, privacy: .public)")
        append("DEBUG", message)
    }

    func error(_ message: String, error: Error? = nil) {
        if let error {
            let nsError = error as NSError
            let detail = "\(message) | domain=\(nsError.domain) code=\(nsError.code) desc=\(nsError.localizedDescription)"
            logger.error("\(detail, privacy: .public)")
            append("ERROR", detail)
        } else {
            logger.error("\(message, privacy: .public)")
            append("ERROR", message)
        }
    }

    var logPath: String {
        fileURL.path
    }

    private func append(_ level: String, _ message: String) {
        queue.async {
            let formatter = ISO8601DateFormatter()
            let line = "[\(formatter.string(from: Date()))] [\(level)] \(message)\n"
            guard let data = line.data(using: .utf8) else { return }

            if FileManager.default.fileExists(atPath: self.fileURL.path) {
                guard let handle = try? FileHandle(forWritingTo: self.fileURL) else { return }
                defer { try? handle.close() }
                do {
                    try handle.seekToEnd()
                    try handle.write(contentsOf: data)
                } catch {
                    return
                }
            } else {
                try? data.write(to: self.fileURL, options: .atomic)
            }
        }
    }
}
