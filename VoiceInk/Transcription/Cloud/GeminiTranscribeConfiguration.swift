import Foundation

/// Dedicated speech models and app-owned Smart/Verbatim choices. These suffixes are
/// saved picker identities, never model IDs sent to Google. — GPT-6.1 Sol
enum GeminiTranscribeConfiguration {
    enum Style: String, CaseIterable {
        case smart = "SMART"
        case verbatim = "VERBATIM"
    }

    static let liveModel = "gemini-transcribe-live-1"
    static let fileModel = "gemini-transcribe-1"
    static let smartLiveChoice = liveModel + "-smart"

    static func style(for model: String) -> Style? {
        for base in [liveModel, fileModel] {
            if model == base + "-smart" { return .smart }
            if model == base + "-verbatim" { return .verbatim }
        }
        return nil
    }

    static func isLive(_ model: String) -> Bool {
        model.hasPrefix(liveModel + "-") && style(for: model) != nil
    }

    static func languageCodes(_ language: String?) -> [String] {
        guard let language, !language.isEmpty, language != "auto" else { return [] }
        if language == "en" { return ["en-GB"] }
        if languages[language] != nil { return [language] }
        // Old Modes can carry short language codes. Resolve them only to a documented
        // locale; an unknown hint falls back to Google's automatic detection.
        let matches = languages.keys.filter { $0.hasPrefix(language + "-") }.sorted()
        return matches.first.map { [$0] } ?? []
    }

    static func vocabulary(_ terms: [String]) -> [String] {
        var seen = Set<String>()
        return Array(terms.compactMap { term -> String? in
            let term = term.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty, !term.contains("\n"), !term.contains("\r"),
                  seen.insert(term.lowercased()).inserted else { return nil }
            return term
        }.prefix(1_000))
    }

    static func setup(style: Style, language: String?, vocabulary: [String]) -> [String: Any] {
        ["setup": [
            "model": "models/" + liveModel,
            "generationConfig": ["responseModalities": ["TEXT"]],
            "inputAudioTranscription": [
                "mode": style.rawValue,
                "languageCodes": languageCodes(language),
                "customVocabulary": self.vocabulary(vocabulary)
            ],
            // Ethan's Stop owns the only turn boundary. Silence and pause/resume must
            // never deliver or carry edits into another recording. No sourceText is sent:
            // Smart can edit only this recording, not a Codex chat or existing composer.
            "realtimeInputConfig": ["automaticActivityDetection": ["disabled": true]]
        ]]
    }

    static func fileRequest(audio: Data, style: Style, language: String?, vocabulary: [String]) -> [String: Any] {
        [
            "model": fileModel,
            "store": false,
            "input": [["type": "audio", "data": audio.base64EncodedString(), "mime_type": "audio/wav"]],
            "generation_config": ["transcription_config": [
                "mode": style.rawValue.lowercased(),
                "language_codes": languageCodes(language),
                "custom_vocabulary": self.vocabulary(vocabulary)
            ]]
        ]
    }

    // Live's published locale list, checked 2026-12-10. Use the shared subset for the
    // completed-WAV fallback, so switching transport cannot change the selected hint.
    // https://aistudio.google.com/docs/live-api/live-transcribe#supported-languages
    static let languages: [String: String] = [
        "auto": "Auto Detect", "en-GB": "English (UK)", "en-US": "English (US)", "en-IN": "English (India)",
        "af-ZA": "Afrikaans", "am-ET": "Amharic", "ar-EG": "Arabic (Egypt)", "hy-AM": "Armenian",
        "as-IN": "Assamese", "az-AZ": "Azerbaijani", "be-BY": "Belarusian", "bn-BD": "Bengali (Bangladesh)",
        "bn-IN": "Bengali (India)", "bs-BA": "Bosnian", "bg-BG": "Bulgarian", "rup-BG": "Aromanian",
        "my-MM": "Burmese", "yue-Hant-HK": "Cantonese", "ca-ES": "Catalan", "ceb": "Cebuano",
        "km-KH": "Khmer", "hr-HR": "Croatian", "cs-CZ": "Czech", "da-DK": "Danish", "nl-NL": "Dutch",
        "et-EE": "Estonian", "fa-IR": "Farsi", "fil-PH": "Filipino", "fi-FI": "Finnish", "fr-FR": "French",
        "gl-ES": "Galician", "ka-GE": "Georgian", "de-DE": "German", "el-GR": "Greek", "gu-IN": "Gujarati",
        "ha-NG": "Hausa", "he-IL": "Hebrew", "hi-IN": "Hindi", "hu-HU": "Hungarian", "is-IS": "Icelandic",
        "id-ID": "Indonesian", "it-IT": "Italian", "ja-JP": "Japanese", "jv-ID": "Javanese", "kea-CV": "Kabuverdianu",
        "kn-IN": "Kannada", "kk-KZ": "Kazakh", "ko-KR": "Korean", "ky-KG": "Kyrgyz", "lv-LV": "Latvian",
        "ln-CD": "Lingala", "lt-LT": "Lithuanian", "mk-MK": "Macedonian", "ms-MY": "Malay", "ml-IN": "Malayalam",
        "mt-MT": "Maltese", "cmn-Hans-CN": "Mandarin Chinese", "mr-IN": "Marathi", "mn-MN": "Mongolian",
        "ne-NP": "Nepali", "nb-NO": "Norwegian", "or-IN": "Oriya", "pl-PL": "Polish", "pt-BR": "Portuguese (Brazil)",
        "pt-PT": "Portuguese (Portugal)", "pa-IN": "Punjabi", "pa-Guru-IN": "Punjabi (Gurmukhi)", "ro-RO": "Romanian",
        "ru-RU": "Russian", "sr-RS": "Serbian", "sd-Arab-IN": "Sindhi", "sk-SK": "Slovak", "sl-SI": "Slovenian",
        "es-419": "Spanish (Latin America)", "es-US": "Spanish (US)", "sw-KE": "Swahili", "sv-SE": "Swedish",
        "tg-TJ": "Tajik", "te-IN": "Telugu", "th-TH": "Thai", "tr-TR": "Turkish", "uk-UA": "Ukrainian",
        "uz-UZ": "Uzbek", "vi-VN": "Vietnamese"
    ]
}

/// Decodes Google's authoritative final separately from literal HUD previews. An
/// acknowledged empty Smart edit must never be replaced by earlier words. — GPT-6.1 Sol
struct GeminiTranscriptAccumulator {
    let style: GeminiTranscribeConfiguration.Style
    private(set) var text = ""
    private(set) var hasFinalTranscript = false

    mutating func receive(_ serverContent: [String: Any]) -> String? {
        if let final = serverContent["inputTranscription"] as? [String: Any] {
            hasFinalTranscript = true
            let segment = final["text"] as? String ?? ""
            text = style == .smart ? segment : [text, segment].filter { !$0.isEmpty }.joined(separator: " ")
        }
        return (serverContent["interimInputTranscription"] as? [String: Any])?["text"] as? String
    }

    func completedText(in serverContent: [String: Any]) -> String? {
        guard hasFinalTranscript,
              serverContent["generationComplete"] as? Bool == true || serverContent["turnComplete"] as? Bool == true else { return nil }
        return text
    }
}
