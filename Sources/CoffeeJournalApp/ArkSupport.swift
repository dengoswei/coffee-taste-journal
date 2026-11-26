import Foundation

#if canImport(UIKit)
import Security

enum CoffeeAPIScenario: String, CaseIterable, Sendable {
    case addBean = "ADD_BEAN"
    case discoverExtraction = "DISCOVER"
    case normalization = "NORMALIZATION"
    case artwork = "ARTWORK"

    func key(_ field: String) -> String { "COFFEE_\(rawValue)_\(field)" }
}

enum CoffeeAPIProvider: String, Sendable {
    case ark, openai

    var defaultBaseURL: URL {
        switch self {
        case .ark: URL(string: "https://ark.cn-beijing.volces.com/api/v3")!
        case .openai: URL(string: "https://api.openai.com/v1")!
        }
    }
}

enum CoffeeAPIConfigurationError: LocalizedError {
    case invalidProvider
    case invalidEndpoint
    case missingKey

    var errorDescription: String? {
        switch self {
        case .invalidProvider: "The configured coffee API provider is unsupported."
        case .invalidEndpoint: "The coffee API endpoint must be a valid HTTPS URL."
        case .missingKey: "The configured coffee API key is missing."
        }
    }
}

struct CoffeeAPIConfiguration: Sendable {
    let provider: CoffeeAPIProvider
    let apiKey: String
    let model: String
    let baseURL: URL

    static func load(
        _ scenario: CoffeeAPIScenario,
        read: (String) -> String? = ArkKeychain.read
    ) throws -> Self {
        func value(_ key: String) -> String? {
            guard let text = read(key)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
                return nil
            }
            return text
        }

        let providerName = value(scenario.key("PROVIDER"))?.lowercased() ?? "ark"
        guard let provider = CoffeeAPIProvider(rawValue: providerName) else {
            throw CoffeeAPIConfigurationError.invalidProvider
        }
        let providerPrefix = provider.rawValue.uppercased()
        let isArtwork = scenario == .artwork
        let legacyModel = provider == .ark ? value(isArtwork ? "ARK_IMAGE_MODEL" : "ARK_MODEL") : nil
        let configuredModel = value(scenario.key("\(providerPrefix)_MODEL")) ?? legacyModel
        let model = switch (provider, isArtwork) {
        case (.ark, true): configuredModel ?? "doubao-seedream-5-0-260128"
        case (.ark, false): ArkCredentials.resolvedModel(storedModel: configuredModel)
        case (.openai, true): configuredModel ?? "gpt-image-2.6-sunburst"
        case (.openai, false): configuredModel ?? "gpt-6-luna"
        }

        let sceneEndpoint = value(scenario.key("\(providerPrefix)_BASE_URL"))
        let endpoint = sceneEndpoint ?? (provider == .ark ? value("ARK_BASE_URL") : nil)
        let baseURL: URL
        if let endpoint {
            guard let url = URL(string: endpoint), url.scheme?.lowercased() == "https",
                  url.host != nil, url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else {
                throw CoffeeAPIConfigurationError.invalidEndpoint
            }
            baseURL = url
        } else {
            baseURL = provider.defaultBaseURL
        }
        let usesProviderHost = baseURL.host?.lowercased() == provider.defaultBaseURL.host
        let sharedKey = provider == .ark ? "ARK_API_KEY" : "OPENAI_API_KEY"
        // An explicit scene endpoint on a different host needs a scene-specific key.
        // Existing shared Ark endpoint/key pairs retain their previous behavior.
        let mayUseSharedKey = usesProviderHost || (provider == .ark && sceneEndpoint == nil)
        let scenarioKey = scenario.key("\(providerPrefix)_API_KEY")
        guard let apiKey = value(scenarioKey) ?? (mayUseSharedKey ? value(sharedKey) : nil) else {
            throw CoffeeAPIConfigurationError.missingKey
        }
        return Self(provider: provider, apiKey: apiKey, model: model, baseURL: baseURL)
    }
}

enum ArkKeychain {
    private static let service = "com.dengos.CoffeeJournal.ark"

    static func seedFromDebugEnvironment() {
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        let shared = ["ARK_API_KEY", "ARK_MODEL", "ARK_BASE_URL", "ARK_IMAGE_MODEL", "OPENAI_API_KEY"]
        let scenarios = CoffeeAPIScenario.allCases.flatMap { scenario in
            ["PROVIDER", "ARK_API_KEY", "ARK_MODEL", "ARK_BASE_URL",
             "OPENAI_API_KEY", "OPENAI_MODEL", "OPENAI_BASE_URL"].map(scenario.key)
        }
        (shared + scenarios).forEach { key in
            guard let value = environment[key]?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
                return
            }
            write(value, for: key)
        }
        #endif
    }

    static func read(_ account: String) -> String? {
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ value: String, for account: String) {
        let data = Data(value.utf8)
        let query = baseQuery(account: account)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = query
            attributes.forEach { addQuery[$0.key] = $0.value }
            SecItemAdd(addQuery as CFDictionary, nil)
        }
    }

    private static func baseQuery(account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }
}
#endif
