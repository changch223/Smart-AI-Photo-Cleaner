//
//  Log.swift
//  Free Photo CleanUp APP
//
//  os.Logger + アプリ内リングバッファ（診断画面用）。写真の内容は決してログに出さない。
//  asset id は Log.short(_:) で先頭 8 文字のみ。
//

import Foundation
import os

enum LogCategory: String, CaseIterable, Sendable {
    case scan, review, delete, ads, purchase, ui, reminder, photos, analytics
}

enum Log {
    /// `-verboseScan YES`（DEBUG のみ）: 1 枚ごとのぼやけ分散や pair の類似度までバッファに出す
    static let verbose: Bool = {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "verboseScan")
        #else
        return false
        #endif
    }()

    /// `-storeShots YES`（DEBUG のみ）: App Store 用スクリーンショット撮影時に広告枠を出さない
    static let storeShots: Bool = {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "storeShots")
        #else
        return false
        #endif
    }()

    private static let subsystem = Bundle.main.bundleIdentifier ?? "FreePhotoCleanUp"
    private static let loggers: [LogCategory: Logger] = {
        var d: [LogCategory: Logger] = [:]
        for c in LogCategory.allCases { d[c] = Logger(subsystem: subsystem, category: c.rawValue) }
        return d
    }()

    static func scan(_ message: @autoclosure () -> String, debug: Bool = false) { write(.scan, message(), debug: debug) }
    static func review(_ message: @autoclosure () -> String) { write(.review, message()) }
    static func delete(_ message: @autoclosure () -> String) { write(.delete, message()) }
    static func ads(_ message: @autoclosure () -> String) { write(.ads, message()) }
    static func purchase(_ message: @autoclosure () -> String) { write(.purchase, message()) }
    static func ui(_ message: @autoclosure () -> String) { write(.ui, message()) }
    static func reminder(_ message: @autoclosure () -> String) { write(.reminder, message()) }
    static func photos(_ message: @autoclosure () -> String) { write(.photos, message()) }
    static func analytics(_ message: @autoclosure () -> String) { write(.analytics, message()) }

    /// asset id の先頭 8 文字
    static func short(_ id: String) -> String { String(id.prefix(8)) }

    /// 現在の phys_footprint（MB）。取得失敗は 0
    static func memoryFootprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return 0 }
        return Double(info.phys_footprint) / 1_048_576
    }

    /// debug = true は os の debug レベルのみ（verbose 起動時だけバッファにも入れる）
    private static func write(_ category: LogCategory, _ message: String, debug: Bool = false) {
        let logger = loggers[category] ?? Logger(subsystem: subsystem, category: category.rawValue)
        if debug {
            logger.debug("\(message, privacy: .public)")
            if verbose { LogStore.shared.append(category: category, message: message) }
        } else {
            logger.info("\(message, privacy: .public)")
            LogStore.shared.append(category: category, message: message)
        }
    }
}

/// 直近 1,000 行のスレッドセーフなリングバッファ。SwiftUI への反映は 0.5 秒単位にまとめる。
final class LogStore: ObservableObject, @unchecked Sendable {
    static let shared = LogStore()
    static let capacity = 1_000

    @Published private(set) var lines: [LogLine] = []

    struct LogLine: Identifiable, Equatable, Sendable {
        let id: Int
        let category: LogCategory
        let text: String            // "HH:mm:ss.SSS [category] message"
    }

    private let lock = NSLock()
    private var buffer: [LogLine] = []
    private var nextID = 0
    private var flushScheduled = false
    private let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    func append(category: LogCategory, message: String) {
        lock.lock()
        let line = LogLine(id: nextID, category: category,
                           text: "\(formatter.string(from: Date())) [\(category.rawValue)] \(message)")
        nextID += 1
        buffer.append(line)
        // 毎回 removeFirst せず、2 倍に達したらまとめて切り詰める
        if buffer.count >= Self.capacity * 2 { buffer.removeFirst(buffer.count - Self.capacity) }
        let needsSchedule = !flushScheduled
        flushScheduled = true
        lock.unlock()
        if needsSchedule {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in flush() }
        }
    }

    /// 全バッファ（最大 capacity 行）をテキスト化
    func exportText() -> String {
        snapshot().map(\.text).joined(separator: "\n")
    }

    func clear() {
        lock.lock(); buffer.removeAll(); lock.unlock()
        DispatchQueue.main.async { [self] in flush() }
    }

    private func snapshot() -> [LogLine] {
        lock.lock(); defer { lock.unlock() }
        return Array(buffer.suffix(Self.capacity))
    }

    private func flush() {
        lock.lock()
        flushScheduled = false
        let s = Array(buffer.suffix(Self.capacity))
        lock.unlock()
        lines = s
    }
}
