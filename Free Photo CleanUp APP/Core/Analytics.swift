//
//  Analytics.swift
//  Free Photo CleanUp APP
//

import Foundation

enum Analytics {
    /// 單一出口，之後可接 SDK。現在は Log 経由（os.Logger + 診断バッファ）
    static func log(_ event: String, _ params: [String: Any] = [:]) {
        UsageReporter.shared.record(event, params)
        if params.isEmpty {
            Log.analytics("event=\(event)")
        } else {
            let p = params.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: " ")
            Log.analytics("event=\(event) \(p)")
        }
    }
}
