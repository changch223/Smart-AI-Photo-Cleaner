//
//  UsageReporter.swift
//  Free Photo CleanUp APP
//
//  利用状況の送信（任意・初期設定はオフ）。送り先が未設定なら画面にも出さず、何も送らない。
//  送るのは下の allowed にある項目だけで、写真、削除した数や容量、エラーの文面は送らない。
//  送り先: TelemetryDeck Ingest API v3  https://docs.telemetrydeck.com/ingest/v3/
//

import Foundation

final class UsageReporter: @unchecked Sendable {
    static let shared = UsageReporter()

    struct Config: Equatable {
        let appID: String
        let namespace: String

        init?(appID: String?, namespace: String?) {
            guard let appID, !appID.isEmpty, let namespace, !namespace.isEmpty,
                  namespace.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil else { return nil }
            self.appID = appID
            self.namespace = namespace
        }

        var url: URL { URL(string: "https://nom.telemetrydeck.com/v3/\(namespace)/")! }
    }

    /// 送る出来事と、その項目
    static let allowed: [String: Set<String>] = [
        "pack_started": ["rounds"],
        "pack_finished": ["rounds", "matches"],
        "pack_left": ["stage", "round"],
        "final_finished": [],
    ]

    private static let optInKey = "UsageReporter.optIn"
    private static let clientKey = "UsageReporter.clientID"
    let config: Config?
    private let defaults: UserDefaults
    private var sessionID = UUID().uuidString
    private let send: (URLRequest) -> Void

    init(config: Config? = Config(appID: Bundle.main.object(forInfoDictionaryKey: "TelemetryDeckAppID") as? String,
                                  namespace: Bundle.main.object(forInfoDictionaryKey: "TelemetryDeckNamespace") as? String),
         defaults: UserDefaults = .standard,
         send: ((URLRequest) -> Void)? = nil) {
        self.config = config
        self.defaults = defaults
        // 失敗しても再送しない（端末に溜めない）
        let session = URLSession(configuration: .ephemeral)
        self.send = send ?? { session.dataTask(with: $0).resume() }
    }

    var isAvailable: Bool { config != nil }

    var isOn: Bool {
        get { isAvailable && defaults.bool(forKey: Self.optInKey) }
        set {
            defaults.set(newValue, forKey: Self.optInKey)
            // 参加するたびに新しい番号を作り、やめたら消す。前後の記録は結び付かない
            sessionID = UUID().uuidString
            if newValue { defaults.set(UUID().uuidString, forKey: Self.clientKey) } else { defaults.removeObject(forKey: Self.clientKey) }
        }
    }

    func record(_ event: String, _ params: [String: Any], now: Date = Date()) {
        guard isOn, let config, let client = defaults.string(forKey: Self.clientKey),
              let body = Self.body(event, params, config: config, client: client, session: sessionID, now: now) else { return }
        var request = URLRequest(url: config.url)
        request.httpMethod = "POST"
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        send(request)
    }

    static func body(_ event: String, _ params: [String: Any], config: Config, client: String, session: String, now: Date) -> Data? {
        guard let keys = allowed[event] else { return nil }
        #if DEBUG
        let test = "true"
        #else
        let test = "false"
        #endif
        var item: [String: Any] = [
            "appID": config.appID, "clientUser": client, "sessionID": session, "type": event,
            "receivedAt": ISO8601DateFormatter().string(from: now), "isTestMode": test,
        ]
        for (k, v) in params where keys.contains(k) {
            if let n = v as? Int { item["Game.\(k)"] = n } else if let s = v as? String { item["Game.\(k)"] = s }
        }
        return try? JSONSerialization.data(withJSONObject: [item])
    }
}
