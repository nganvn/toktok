import SwiftUI
import Photos
#if os(macOS)
import AppKit
#else
import UIKit
#endif

struct ContentView: View {
    struct DownloaderConfig {
        let ajaxURL: URL
        let nonce: String
        let fetchedAt: Date
    }

    enum LoadingPhase {
        case preview
        case download
    }

    private let fallbackAjaxURL = URL(string: "https://tcc-agency.com/wp-admin/admin-ajax.php")!
    private let configPageURL = URL(string: "https://tcc-agency.com/tiktok-download/")!

    @State private var url: String = ""
    @State private var isLoading = false
    @State private var loadingPhase: LoadingPhase?
    @State private var message: String?
    @State private var previewTitle: String?
    @State private var previewThumbnailURL: URL?
    @State private var downloadVideoURL: URL?
    @State private var didDownload = false
    @State private var downloaderConfig: DownloaderConfig?

    var body: some View {
        VStack(spacing: 20) {
            if isLoading {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(loadingPhase == .download ? "Downloading video..." : "Loading video info...")
                        .font(.subheadline)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(.orange.opacity(0.12))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(.orange.opacity(0.3), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            if didDownload {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Downloaded")
                        .font(.headline)
                    if let previewTitle {
                        Text(previewTitle)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(.green.opacity(0.12))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(.green.opacity(0.35), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            if let previewTitle {
                VStack(alignment: .leading, spacing: 6) {
                    AsyncImage(url: previewThumbnailURL) { phase in
                        switch phase {
                        case .empty:
                            ZStack {
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(.secondary.opacity(0.12))
                                if previewThumbnailURL == nil {
                                    Image(systemName: "photo")
                                        .foregroundStyle(.secondary)
                                } else {
                                    ProgressView()
                                }
                            }
                        case .success(let image):
                            image
                                .resizable()
                                .scaledToFill()
                        case .failure:
                            ZStack {
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(.secondary.opacity(0.12))
                                Image(systemName: "photo")
                                    .foregroundStyle(.secondary)
                            }
                        @unknown default:
                            EmptyView()
                        }
                    }
                    .frame(height: 180)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 10))

                    Text("Ready to download")
                        .font(.headline)
                    Text(previewTitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(.blue.opacity(0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(.blue.opacity(0.28), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            if let message, !message.isEmpty, message != url {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Message")
                        .font(.headline)
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .lineLimit(3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(.blue.opacity(0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(.blue.opacity(0.28), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            VStack(spacing: 12) {
                Button("Paste Link") {
                    Task {
                        await pasteFromClipboard()
                    }
                }
                .disabled(isLoading)
                .buttonStyle(.bordered)
                .controlSize(.large)
                .frame(maxWidth: .infinity)

                if previewTitle != nil, !didDownload {
                    Button("Download Video") {
                        Task {
                            await downloadVideo(urlString: url)
                        }
                    }
                    .disabled(downloadVideoURL == nil)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding()
        .task {
            await fetchDownloaderConfigIfNeeded()
        }
    }

    func pasteFromClipboard() async {
        let clipboardText: String?

        #if os(macOS)
        clipboardText = NSPasteboard.general.string(forType: .string)
        #else
        clipboardText = UIPasteboard.general.string
        #endif

        guard let clipboardText, !clipboardText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            message = "Clipboard is empty"
            previewTitle = nil
            previewThumbnailURL = nil
            downloadVideoURL = nil
            didDownload = false
            return
        }

        url = clipboardText.trimmingCharacters(in: .whitespacesAndNewlines)
        await loadVideoPreview(urlString: url)
    }

    func loadVideoPreview(urlString: String) async {
        await MainActor.run {
            isLoading = true
            loadingPhase = .preview
            message = nil
            didDownload = false
        }

        do {
            let preview = try await requestVideoPreview(urlString: urlString, forceRefreshConfig: false)

            await MainActor.run {
                previewTitle = preview.title
                previewThumbnailURL = preview.thumbnailURL
                downloadVideoURL = preview.videoURL
                message = nil
            }
        } catch {
            do {
                let preview = try await requestVideoPreview(urlString: urlString, forceRefreshConfig: true)

                await MainActor.run {
                    previewTitle = preview.title
                    previewThumbnailURL = preview.thumbnailURL
                    downloadVideoURL = preview.videoURL
                    message = nil
                }
            } catch {
                await MainActor.run {
                    previewTitle = nil
                    previewThumbnailURL = nil
                    downloadVideoURL = nil
                    message = "Error: \(error.localizedDescription)"
                }
            }
        }

        await MainActor.run {
            isLoading = false
        }
    }

    func downloadVideo(urlString: String) async {
        guard let videoURL = downloadVideoURL else {
            await MainActor.run { message = "Please paste a valid link first" }
            return
        }

        await MainActor.run {
            isLoading = true
            loadingPhase = .download
            message = nil
            didDownload = false
        }

        do {
            let (videoData, response) = try await URLSession.shared.data(from: videoURL)

            guard let httpResponse = response as? HTTPURLResponse,
                  httpResponse.statusCode == 200
            else {
                throw NSError(domain: "DownloadError", code: -1)
            }

            try await saveVideoToPhotos(data: videoData)

            await MainActor.run {
                didDownload = true
                message = nil
            }

        } catch {
            await MainActor.run {
                didDownload = false
                message = "Error: \(error.localizedDescription)"
            }
        }

        await MainActor.run {
            isLoading = false
            loadingPhase = nil
        }
    }
    
    func createBody(boundary: String, parameters: [String: String]) -> Data {
        var body = Data()

        for (key, value) in parameters {
            body.append("--\(boundary)\r\n".data(using: .utf8)!)
            body.append("Content-Disposition: form-data; name=\"\(key)\"\r\n\r\n".data(using: .utf8)!)
            body.append("\(value)\r\n".data(using: .utf8)!)
        }

        body.append("--\(boundary)--\r\n".data(using: .utf8)!)
        return body
    }

    func extractThumbnailURL(from dataDict: [String: Any], medias: [[String: Any]]) -> URL? {
        let stringCandidates: [String?] = [
            dataDict["thumbnail"] as? String,
            dataDict["thumb"] as? String,
            dataDict["cover"] as? String,
            dataDict["image"] as? String,
            dataDict["poster"] as? String,
            medias.first?["thumbnail"] as? String,
            medias.first?["thumb"] as? String,
            medias.first?["cover"] as? String,
            medias.first?["image"] as? String,
            medias.first?["poster"] as? String
        ]

        for candidate in stringCandidates {
            guard let candidate = candidate?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !candidate.isEmpty,
                  let url = URL(string: candidate)
            else {
                continue
            }

            return url
        }

        return nil
    }

    func requestVideoPreview(urlString: String, forceRefreshConfig: Bool) async throws -> (title: String, thumbnailURL: URL?, videoURL: URL) {
        guard let config = await fetchDownloaderConfigIfNeeded(forceRefresh: forceRefreshConfig) else {
            throw NSError(domain: "ConfigError", code: -1, userInfo: [NSLocalizedDescriptionKey: "Unable to load downloader config"])
        }

        let boundary = "Boundary-\(UUID().uuidString)"
        var request = URLRequest(url: config.ajaxURL)
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")

        let body = createBody(
            boundary: boundary,
            parameters: [
                "action": "process_tiktok_url",
                "nonce": config.nonce,
                "url": urlString
            ]
        )

        request.httpBody = body

        let (data, _) = try await URLSession.shared.data(for: request)

        guard
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let success = json["success"] as? Bool, success,
            let dataDict = json["data"] as? [String: Any],
            let medias = dataDict["medias"] as? [[String: Any]]
        else {
            throw NSError(domain: "ParseError", code: -1, userInfo: [NSLocalizedDescriptionKey: "Unable to load video info"])
        }

        let title = dataDict["title"] as? String ?? "Untitled video"
        let videoURLString = medias.first(where: {
            ($0["quality"] as? String) == "hd_no_watermark"
        })?["url"] as? String
        let thumbnailURL = extractThumbnailURL(from: dataDict, medias: medias)

        guard let videoURLString, let videoURL = URL(string: videoURLString) else {
            throw NSError(domain: "NoVideo", code: -1, userInfo: [NSLocalizedDescriptionKey: "No downloadable video found"])
        }

        return (title: title, thumbnailURL: thumbnailURL, videoURL: videoURL)
    }

    func fetchDownloaderConfigIfNeeded(forceRefresh: Bool = false) async -> DownloaderConfig? {
        if !forceRefresh,
           let downloaderConfig,
           Calendar.current.isDate(downloaderConfig.fetchedAt, inSameDayAs: Date()) {
            return downloaderConfig
        }

        if forceRefresh {
            await MainActor.run {
                downloaderConfig = nil
            }
        }

        var request = URLRequest(url: configPageURL)
        request.httpMethod = "GET"
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        request.setValue("keep-alive", forHTTPHeaderField: "Connection")
        request.setValue("navigate", forHTTPHeaderField: "Sec-Fetch-Mode")
        request.setValue("same-origin", forHTTPHeaderField: "Sec-Fetch-Site")
        request.setValue("document", forHTTPHeaderField: "Sec-Fetch-Dest")

        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            guard let html = String(data: data, encoding: .utf8) else {
                return nil
            }

            guard let config = parseDownloaderConfig(from: html) else {
                return nil
            }

            await MainActor.run {
                downloaderConfig = config
            }

            return config
        } catch {
            return nil
        }
    }

    func parseDownloaderConfig(from html: String) -> DownloaderConfig? {
        let pattern = #"var\s+tiktok_downloader\s*=\s*\{[\s\S]*?"ajaxurl":\s*"([^"]+)"[\s\S]*?"nonce":\s*"([^"]+)"[\s\S]*?\}"#

        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return nil
        }

        let range = NSRange(html.startIndex..., in: html)
        guard let match = regex.firstMatch(in: html, range: range),
              let ajaxRange = Range(match.range(at: 1), in: html),
              let nonceRange = Range(match.range(at: 2), in: html)
        else {
            return nil
        }

        let ajaxURLString = html[ajaxRange].replacingOccurrences(of: "\\/", with: "/")
        let nonce = String(html[nonceRange])

        guard let ajaxURL = URL(string: ajaxURLString), !nonce.isEmpty else {
            return nil
        }

        return DownloaderConfig(ajaxURL: ajaxURL, nonce: nonce, fetchedAt: Date())
    }
    
    func saveVideoToPhotos(data: Data) async throws {
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp4")
        try data.write(to: tempURL)

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.requestAuthorization { status in
                guard status == .authorized || status == .limited else {
                    continuation.resume(throwing: NSError(domain: "PermissionDenied", code: -1))
                    return
                }

                PHPhotoLibrary.shared().performChanges({
                    PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: tempURL)
                }) { success, error in
                    if success {
                        continuation.resume(returning: ())
                    } else {
                        continuation.resume(throwing: error ?? NSError(domain: "SaveError", code: -1))
                    }
                }
            }
        }
    }
}
