import Foundation
import UniformTypeIdentifiers

struct GoogleDriveUploadService: DriveUploading {
    let transport: DriveTransport
    let maxAttempts: Int

    init(transport: DriveTransport, maxAttempts: Int = 3) {
        self.transport = transport
        self.maxAttempts = maxAttempts
    }

    func upload(files: [URL], to folder: DriveFolder, accessToken: String) async throws -> UploadResult {
        var uploadedIDs: [String] = []
        var uploadedNames: [String] = []

        for file in files {
            let response = try await uploadSingle(file: file, folder: folder, accessToken: accessToken)
            uploadedIDs.append(response.id)
            uploadedNames.append(response.name)
        }

        return UploadResult(uploadedFileIds: uploadedIDs, uploadedFileNames: uploadedNames, folderId: folder.id)
    }

    private func uploadSingle(file: URL, folder: DriveFolder, accessToken: String) async throws -> DriveUploadResponse {
        let body = try MultipartUploadBody.make(fileURL: file, folderID: folder.id)
        var request = URLRequest(url: URL(string: "https://www.googleapis.com/upload/drive/v3/files?uploadType=multipart")!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(body.contentType, forHTTPHeaderField: "Content-Type")
        request.httpBody = body.data

        var lastError: Error?
        for attempt in 1 ... maxAttempts {
            do {
                let (data, response) = try await transport.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    throw SmartScanError.uploadFailed("Google Drive upload returned an invalid response.")
                }

                if 200 ..< 300 ~= http.statusCode {
                    return try JSONDecoder().decode(DriveUploadResponse.self, from: data)
                }

                if http.statusCode >= 500, attempt < maxAttempts {
                    continue
                }

                throw SmartScanError.uploadFailed("Google Drive upload failed with status \(http.statusCode).")
            } catch {
                lastError = error
                if attempt == maxAttempts {
                    break
                }
            }
        }

        throw lastError ?? SmartScanError.uploadFailed("Google Drive upload failed.")
    }
}

struct MultipartUploadBody {
    let data: Data
    let contentType: String

    static func make(fileURL: URL, folderID: String) throws -> MultipartUploadBody {
        let boundary = "smartscan-\(UUID().uuidString)"
        let fileData = try Data(contentsOf: fileURL)
        let mimeType = UTType(filenameExtension: fileURL.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        let metadata = [
            "name": fileURL.lastPathComponent,
            "parents": [folderID]
        ] as [String: Any]
        let metadataData = try JSONSerialization.data(withJSONObject: metadata, options: [])

        var body = Data()
        body.appendString("--\(boundary)\r\n")
        body.appendString("Content-Type: application/json; charset=UTF-8\r\n\r\n")
        body.append(metadataData)
        body.appendString("\r\n--\(boundary)\r\n")
        body.appendString("Content-Type: \(mimeType)\r\n\r\n")
        body.append(fileData)
        body.appendString("\r\n--\(boundary)--\r\n")

        return MultipartUploadBody(
            data: body,
            contentType: "multipart/related; boundary=\(boundary)"
        )
    }
}

private struct DriveUploadResponse: Decodable {
    let id: String
    let name: String
}

private extension Data {
    mutating func appendString(_ string: String) {
        append(Data(string.utf8))
    }
}
