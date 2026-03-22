import Foundation

struct GoogleDriveFolderService: DriveFolderProviding {
    let transport: DriveTransport

    func listFolders(accessToken: String, query: String?) async throws -> [DriveFolder] {
        var components = URLComponents(string: "https://www.googleapis.com/drive/v3/files")!
        let escapedQuery = (query ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let q: String
        if escapedQuery.isEmpty {
            q = "mimeType='application/vnd.google-apps.folder' and trashed=false"
        } else {
            q = "mimeType='application/vnd.google-apps.folder' and trashed=false and name contains '\(escapedQuery.replacingOccurrences(of: "'", with: "\\'"))'"
        }

        components.queryItems = [
            URLQueryItem(name: "q", value: q),
            URLQueryItem(name: "fields", value: "files(id,name)")
        ]

        var request = URLRequest(url: components.url!)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await transport.data(for: request)
        guard let http = response as? HTTPURLResponse, 200 ..< 300 ~= http.statusCode else {
            throw SmartScanError.uploadFailed("Google Drive folder lookup failed.")
        }

        let decoded = try JSONDecoder().decode(FolderListResponse.self, from: data)
        return decoded.files.map {
            DriveFolder(id: $0.id, name: $0.name, pathHint: "Google Drive")
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

private struct FolderListResponse: Decodable {
    let files: [DriveFolderResponse]
}

private struct DriveFolderResponse: Decodable {
    let id: String
    let name: String
}
