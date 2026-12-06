import Foundation
import Security

/// Запасные провайдеры ИИ (пункт 5.1): всё, что говорит на OpenAI-совместимом
/// `/chat/completions`. Ollama и LM Studio на этом же Mac, облако (OpenAI, Groq, OpenRouter) —
/// только по явному включению.
///
/// Принцип №2: текст диктовки уходит ТОЛЬКО выбранному провайдеру. В лог — коды и длины.
struct OpenAICompatibleProvider: VoiceLLM {
    let baseURL: URL
    let model: String
    let apiKey: String?

    func process(_ text: String, task: VoiceAITask) async throws -> String {
        var req = URLRequest(url: baseURL.appendingPathComponent("chat/completions"), timeoutInterval: 60)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let apiKey, !apiKey.isEmpty { req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization") }
        let body: [String: Any] = [
            "model": model, "temperature": task.temperature, "stream": false,
            "messages": [["role": "system", "content": task.instructions], ["role": "user", "content": text]],
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        // Без кэша и cookie: ответ модели на диске не нужен никому.
        let cfg = URLSessionConfiguration.ephemeral
        cfg.urlCache = nil
        let (data, resp) = try await URLSession(configuration: cfg).data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { kbLog("voice-ai: \(baseURL.host ?? "?") ответил HTTP \(code)"); throw VoiceAIError.badOutput }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let msg = (json["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any],
              let content = msg["content"] as? String else { throw VoiceAIError.badOutput }
        // Рассуждающие модели (qwen3, deepseek-r1) присылают <think>…</think> перед ответом.
        return content.replacingOccurrences(of: "(?s)<think>.*?</think>", with: "", options: .regularExpression)
    }
}

enum VoiceAIRemote {
    /// Ollama: только этот Mac. Любой другой адрес отклоняем, чтобы «локальная» модель не
    /// оказалась сервером в интернете из-за опечатки.
    static func ollama() -> VoiceLLM? {
        let s = AppSettings.shared
        guard let url = URL(string: s.voiceOllamaURL), isLocal(url), !s.voiceOllamaModel.isEmpty else {
            kbLog("voice-ai: Ollama не настроена или адрес не localhost"); return nil
        }
        return OpenAICompatibleProvider(baseURL: url, model: s.voiceOllamaModel, apiKey: nil)
    }

    static func cloud() -> VoiceLLM? {
        let s = AppSettings.shared
        let p = CloudProvider.current
        guard s.voiceCloudEnabled, let url = p.baseURL, url.scheme == "https",
              !s.voiceCloudModel.isEmpty, let key = CloudKey.read(p.id), !key.isEmpty else {
            kbLog("voice-ai: облако выключено или не настроено"); return nil
        }
        return p.anthropic ? AnthropicProvider(model: s.voiceCloudModel, apiKey: key)
                           : OpenAICompatibleProvider(baseURL: url, model: s.voiceCloudModel, apiKey: key)
    }

    /// Готово ли облако к работе: включено, есть адрес https, модель и ключ. Для предупреждений в UI.
    static var cloudReady: Bool {
        let s = AppSettings.shared, p = CloudProvider.current
        return s.voiceCloudEnabled && p.baseURL?.scheme == "https" && !s.voiceCloudModel.isEmpty
            && !(CloudKey.read(p.id) ?? "").isEmpty
    }

    static func isLocal(_ url: URL) -> Bool {
        ["localhost", "127.0.0.1", "::1", "[::1]"].contains(url.host?.lowercased() ?? "")
    }
}

/// API-ключ облака — только в Keychain (пункт 5.1), не в UserDefaults.
enum CloudKey {
    /// Свой ключ у каждого провайдера: переключение OpenAI ↔ Anthropic не теряет ключи.
    private static func query(_ provider: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "app.textkit") + ".cloud-ai",
         kSecAttrAccount as String: "api-key." + provider]
    }

    static func read(_ provider: String) -> String? {
        var q = query(provider)
        q[kSecReturnData as String] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    @discardableResult
    static func write(_ key: String, for provider: String) -> Bool {
        SecItemDelete(query(provider) as CFDictionary)
        guard !key.isEmpty else { return true }
        var q = query(provider)
        q[kSecValueData as String] = Data(key.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }
}

// MARK: - Облачные провайдеры

/// Провайдер облачного ИИ: адрес, протокол, где взять список моделей.
struct CloudProvider {
    let id: String
    let name: String
    let fixedURL: String?          // nil — «свой адрес» из настроек
    let anthropic: Bool            // свой протокол Messages API, не OpenAI-совместимый
    /// Модели на случай, если список не загрузился. Только для Anthropic, у остальных — с сервера.
    let knownModels: [String]

    var baseURL: URL? { URL(string: fixedURL ?? AppSettings.shared.voiceCloudURL) }

    static let all: [CloudProvider] = [
        .init(id: "openai", name: "OpenAI", fixedURL: "https://api.openai.com/v1", anthropic: false, knownModels: []),
        .init(id: "anthropic", name: "Anthropic (Claude)", fixedURL: "https://api.anthropic.com/v1", anthropic: true,
              knownModels: ["claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5"]),
        .init(id: "openrouter", name: "OpenRouter", fixedURL: "https://openrouter.ai/api/v1", anthropic: false, knownModels: []),
        .init(id: "groq", name: "Groq", fixedURL: "https://api.groq.com/openai/v1", anthropic: false, knownModels: []),
        .init(id: "custom", name: "", fixedURL: nil, anthropic: false, knownModels: []),
    ]
    static var current: CloudProvider { all.first { $0.id == AppSettings.shared.voiceCloudProvider } ?? all[0] }

    /// Список моделей с сервера провайдера (GET /models). Ключ уходит только этому провайдеру.
    func fetchModels(key: String) async -> [String]? {
        guard let base = baseURL, base.scheme == "https" else { return nil }
        var req = URLRequest(url: base.appendingPathComponent("models"), timeoutInterval: 10)
        if anthropic {
            req.setValue(key, forHTTPHeaderField: "x-api-key")
            req.setValue(AnthropicProvider.apiVersion, forHTTPHeaderField: "anthropic-version")
        } else if !key.isEmpty {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        let cfg = URLSessionConfiguration.ephemeral; cfg.urlCache = nil
        guard let (data, resp) = try? await URLSession(configuration: cfg).data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = json["data"] as? [[String: Any]] else {
            kbLog("voice-ai: список моделей \(id) не получен"); return nil
        }
        // Только текстовые чат-модели: эмбеддинги, речь и картинки для переписывания текста не годятся.
        let skip = ["embed", "tts", "whisper", "audio", "realtime", "transcribe", "image", "dall-e", "moderation", "search", "guard"]
        let ids = list.compactMap { $0["id"] as? String }.filter { id in !skip.contains { id.lowercased().contains($0) } }
        kbLog("voice-ai: список моделей \(id): \(ids.count)")
        return anthropic ? ids : ids.sorted()   // Anthropic отдаёт новые первыми — этот порядок и нужен
    }
}

/// Anthropic Messages API (raw HTTP: официального SDK для Swift нет).
/// Без temperature: новые модели Claude отклоняют её с ошибкой 400. Усилие low — диктовке важна скорость.
struct AnthropicProvider: VoiceLLM {
    static let apiVersion = "2026-10-21"
    let model: String
    let apiKey: String

    func process(_ text: String, task: VoiceAITask) async throws -> String {
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!, timeoutInterval: 60)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        req.setValue(Self.apiVersion, forHTTPHeaderField: "anthropic-version")
        var body: [String: Any] = [
            "model": model, "max_tokens": 16000,
            "system": task.instructions,
            "messages": [["role": "user", "content": text]],
            "output_config": ["effort": "low"],
        ]
        // Серверный запасной вариант при отказе модели: если Claude откажется переписывать (ложное
        // срабатывание фильтра), API сам повторит на подходящей модели, а не вернёт пустоту.
        if ["claude-opus-5-5", "claude-sonnet-5-5", "claude-fable-5-2", "claude-fable-5-1", "claude-opus-5"].contains(model) {
            req.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
            body["fallbacks"] = "default"
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let cfg = URLSessionConfiguration.ephemeral; cfg.urlCache = nil
        let (data, resp) = try await URLSession(configuration: cfg).data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { kbLog("voice-ai: api.anthropic.com ответил HTTP \(code)"); throw VoiceAIError.badOutput }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw VoiceAIError.badOutput }
        if json["stop_reason"] as? String == "refusal" { kbLog("voice-ai: Claude отказался обрабатывать"); throw VoiceAIError.badOutput }
        let out = (json["content"] as? [[String: Any]] ?? [])
            .filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
        guard !out.isEmpty else { throw VoiceAIError.badOutput }
        return out
    }
}
