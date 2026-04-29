import SwiftUI
import Photos
#if os(macOS)
import AppKit
#else
import UIKit
#endif

struct ContentView: View {
    enum LoadingPhase {
        case preview
        case download
    }

    @State private var url: String = ""
    @State private var isLoading = false
    @State private var loadingPhase: LoadingPhase?
    @State private var message: String?
    @State private var previewTitle: String?
    @State private var previewThumbnailURL: URL?
    @State private var downloadVideoURL: URL?
    @State private var didDownload = false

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
            let preview = try await requestVideoPreview(urlString: urlString)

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
    
    func requestVideoPreview(urlString: String) async throws -> (title: String, thumbnailURL: URL?, videoURL: URL) {
        guard let encodedURL = urlString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let apiURL = URL(string: "https://tikwm.com/api/?url=\(encodedURL)")
        else {
            throw NSError(domain: "InvalidURL", code: -1, userInfo: [NSLocalizedDescriptionKey: "Invalid TikTok URL"])
        }

        var request = URLRequest(url: apiURL)
        request.httpMethod = "GET"
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        request.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        request.setValue("https://trondbargie.nl", forHTTPHeaderField: "Origin")
        request.setValue("https://trondbargie.nl/", forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")

        let (data, _) = try await URLSession.shared.data(for: request)

        guard
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let code = json["code"] as? Int, code == 0,
            let dataDict = json["data"] as? [String: Any]
        else {
            throw NSError(domain: "ParseError", code: -1, userInfo: [NSLocalizedDescriptionKey: "Unable to load video info"])
        }

        let title = dataDict["title"] as? String ?? "Untitled video"
        let thumbnailURL = (dataDict["cover"] as? String).flatMap { URL(string: $0) }

        guard let playURLString = dataDict["play"] as? String,
              let videoURL = URL(string: playURLString)
        else {
            throw NSError(domain: "NoVideo", code: -1, userInfo: [NSLocalizedDescriptionKey: "No downloadable video found"])
        }

        return (title: title, thumbnailURL: thumbnailURL, videoURL: videoURL)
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
