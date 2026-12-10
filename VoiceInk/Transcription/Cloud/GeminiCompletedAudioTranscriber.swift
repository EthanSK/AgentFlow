import Foundation

/// Completed-WAV counterpart of Gemini Live. A failed socket retries this recording
/// once with the same Smart/Verbatim style, language and Vocabulary. — GPT-6.1 Sol
enum GeminiCompletedAudioTranscriber {
    static func transcribe(audio: Data, apiKey: String, style: GeminiTranscribeConfiguration.Style,
                           language: String?, vocabulary: [String]) async throws -> String {
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let needsUpload = audio.count > 60_000_000
        var body = GeminiTranscribeConfiguration.fileRequest(audio: needsUpload ? Data() : audio, style: style, language: language, vocabulary: vocabulary)
        // Inline bodies are capped at 100 MB including base64. Larger WAVs use the
        // provider's transient Files store instead; neither path persists an interaction.
        var uploadedFile: String?
        if needsUpload {
            let file = try await upload(audio, apiKey: apiKey, session: session)
            uploadedFile = file.name
            body["input"] = [["type": "audio", "uri": file.uri, "mime_type": "audio/wav"]]
        }
        do {
            var request = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/interactions")!)
            request.httpMethod = "POST"
            request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.timeoutInterval = 600
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (data, response) = try await session.data(for: request)
            try requireSuccess(response)
            let text = try parse(data)
            if let uploadedFile { await removeUpload(uploadedFile, apiKey: apiKey, session: session) }
            return text
        } catch {
            if let uploadedFile { await removeUpload(uploadedFile, apiKey: apiKey, session: session) }
            throw error
        }
    }

    static func parse(_ data: Data) throws -> String {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["status"] as? String == "completed" else {
            throw CloudTranscriptionError.noTranscriptionReturned
        }
        // Observed synthetic silence returns no `steps`, with completed status and
        // zero output tokens. This is a valid empty recognition, not a decode failure.
        if object["steps"] == nil,
           object["model"] as? String == GeminiTranscribeConfiguration.fileModel,
           let usage = object["usage"] as? [String: Any],
           usage["total_output_tokens"] as? Int == 0 { return "" }
        guard let steps = object["steps"] as? [[String: Any]] else {
            throw CloudTranscriptionError.noTranscriptionReturned
        }
        var texts: [String] = []
        for step in steps where step["type"] as? String == "model_output" {
            guard let content = step["content"] as? [[String: Any]] else { continue }
            for part in content where part["type"] as? String == "text" {
                guard let text = part["text"] as? String else { throw CloudTranscriptionError.noTranscriptionReturned }
                texts.append(text)
            }
        }
        guard !texts.isEmpty else { throw CloudTranscriptionError.noTranscriptionReturned }
        return texts.joined(separator: "\n")
    }

    private static func requireSuccess(_ response: URLResponse) throws {
        guard let response = response as? HTTPURLResponse else { throw CloudTranscriptionError.noTranscriptionReturned }
        guard (200..<300).contains(response.statusCode) else {
            // Provider bodies can echo private content. Keep only the HTTP status.
            throw CloudTranscriptionError.apiRequestFailed(statusCode: response.statusCode, message: "Gemini transcription request failed")
        }
    }

    private static func upload(_ audio: Data, apiKey: String, session: URLSession) async throws -> (name: String, uri: String) {
        var start = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/upload/v1beta/files")!)
        start.httpMethod = "POST"
        start.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        start.setValue("resumable", forHTTPHeaderField: "X-Goog-Upload-Protocol")
        start.setValue("start", forHTTPHeaderField: "X-Goog-Upload-Command")
        start.setValue(String(audio.count), forHTTPHeaderField: "X-Goog-Upload-Header-Content-Length")
        start.setValue("audio/wav", forHTTPHeaderField: "X-Goog-Upload-Header-Content-Type")
        start.setValue("application/json", forHTTPHeaderField: "Content-Type")
        start.httpBody = Data("{\"file\":{\"display_name\":\"Agent Flow recording\"}}".utf8)
        let (_, response) = try await session.data(for: start)
        try requireSuccess(response)
        guard let location = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "X-Goog-Upload-URL"),
              let url = URL(string: location), url.scheme == "https", url.host == "generativelanguage.googleapis.com" else {
            throw CloudTranscriptionError.noTranscriptionReturned
        }
        var upload = URLRequest(url: url)
        upload.httpMethod = "POST"
        upload.setValue("0", forHTTPHeaderField: "X-Goog-Upload-Offset")
        upload.setValue("upload, finalize", forHTTPHeaderField: "X-Goog-Upload-Command")
        upload.timeoutInterval = 600
        let (data, uploadedResponse) = try await session.upload(for: upload, from: audio)
        try requireSuccess(uploadedResponse)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let file = object["file"] as? [String: Any],
              let name = file["name"] as? String, name.hasPrefix("files/"),
              let uri = file["uri"] as? String else { throw CloudTranscriptionError.noTranscriptionReturned }
        return (name, uri)
    }

    private static func removeUpload(_ name: String, apiKey: String, session: URLSession) async {
        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/" + name) else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.timeoutInterval = 15
        _ = try? await session.data(for: request)
    }
}
