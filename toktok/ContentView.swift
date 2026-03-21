import SwiftUI
import Photos
#if os(macOS)
import AppKit
#else
import UIKit
#endif

struct ContentView: View {
    @State private var url: String = ""
    @State private var isLoading = false
    @State private var message: String?

    var body: some View {
        VStack(spacing: 20) {
            TextField("Enter TikTok URL", text: $url)
                .textFieldStyle(.roundedBorder)
                .padding()

            Button("Paste Link") {
                pasteFromClipboard()
            }
            .disabled(isLoading)

            if isLoading {
                ProgressView()
            } else {
                Button("Download Video") {
                    Task {
                        await downloadVideo(urlString: url)
                    }
                }
                .disabled(url.isEmpty)
            }

            if let message = message {
                Text(message)
                    .foregroundColor(.red)
                    .padding()
            }
        }
        .padding()
    }

    func pasteFromClipboard() {
        let clipboardText: String?

        #if os(macOS)
        clipboardText = NSPasteboard.general.string(forType: .string)
        #else
        clipboardText = UIPasteboard.general.string
        #endif

        guard let clipboardText, !clipboardText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            message = "Clipboard is empty"
            return
        }

        url = clipboardText.trimmingCharacters(in: .whitespacesAndNewlines)
        message = nil
    }

    func downloadVideo(urlString: String) async {
        guard let requestURL = URL(string: "https://tcc-agency.com/wp-admin/admin-ajax.php") else {
            await MainActor.run { message = "Invalid API URL" }
            return
        }

        await MainActor.run {
            isLoading = true
            message = nil
        }

        do {
            // MARK: - 1. Create multipart form-data
            let boundary = "Boundary-\(UUID().uuidString)"
            var request = URLRequest(url: requestURL)
            request.httpMethod = "POST"
            request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")

            let body = createBody(
                boundary: boundary,
                parameters: [
                    "action": "process_tiktok_url",
                    "nonce": "bfbc5d57f3",
                    "url": urlString
                ]
            )

            request.httpBody = body

            // MARK: - 2. Call API
            let (data, _) = try await URLSession.shared.data(for: request)

            guard
                let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                let success = json["success"] as? Bool, success,
                let dataDict = json["data"] as? [String: Any],
                let medias = dataDict["medias"] as? [[String: Any]]
            else {
                throw NSError(domain: "ParseError", code: -1)
            }

            // MARK: - 3. Get HD video URL
            guard let videoURLString = medias.first(where: {
                ($0["quality"] as? String) == "hd_no_watermark"
            })?["url"] as? String,
                  let videoURL = URL(string: videoURLString)
            else {
                throw NSError(domain: "NoVideo", code: -1)
            }

            // MARK: - 4. Download (auto follow redirect)
            let (videoData, response) = try await URLSession.shared.data(from: videoURL)

            guard let httpResponse = response as? HTTPURLResponse,
                  httpResponse.statusCode == 200
            else {
                throw NSError(domain: "DownloadError", code: -1)
            }

            // MARK: - 5. Save to Photos
            try await saveVideoToPhotos(data: videoData)

            await MainActor.run {
                message = "Download success!"
            }

        } catch {
            await MainActor.run {
                message = "Error: \(error.localizedDescription)"
            }
        }

        await MainActor.run {
            isLoading = false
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
