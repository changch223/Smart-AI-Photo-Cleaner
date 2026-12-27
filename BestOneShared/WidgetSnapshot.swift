//
//  WidgetSnapshot.swift
//  アプリ本体とウィジェットの両方で使う。App Group 内のファイルで受け渡す
//

import Foundation

enum DayKey {
    /// yyyy-MM-dd（端末の暦日。和暦などの設定に左右されない）
    static func day(_ date: Date, calendar: Calendar = .current) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let c = gregorian.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// yyyy-MM
    static func month(_ date: Date, calendar: Calendar = .current) -> String {
        String(day(date, calendar: calendar).prefix(7))
    }

    /// yyyy-MM の月の 1 日
    static func date(ofMonth key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2, (1...12).contains(parts[1]) else { return nil }
        return Calendar(identifier: .gregorian).date(from: DateComponents(year: parts[0], month: parts[1], day: 1))
    }

    static func monthTitle(_ key: String) -> String {
        date(ofMonth: key)?.formatted(.dateTime.year().month(.wide)) ?? key
    }
}

struct WidgetSnapshot: Codable, Equatable {
    /// 回数ではなく日付で渡す。日や月が変わっても、ウィジェット側で正しく数えられる
    var playedDays: Set<String> = []
    var albumCount = 0
    /// 写真の説明に使う月（今月の 1 枚）。nil ならアルバムの最新の写真
    var photoMonth: String?
    /// 写真の識別子。写真が変わったかどうかの判定に使う
    var photoID: String?
    /// 写真の編集日時。切り抜きなどのあとで、編集前の写真を残さない
    var photoEdited: Date?

    func daysPlayed(inMonthOf date: Date) -> Int {
        let month = DayKey.month(date)
        return playedDays.filter { $0.hasPrefix(month) }.count
    }

    func hasPlayed(on date: Date) -> Bool { playedDays.contains(DayKey.day(date)) }
}

struct WidgetFiles {
    static let groupID = "group.CHIA.Free-Photo-CleanUp-APP"
    static let packURL = URL(string: "bestone://pack")!
    static let albumURL = URL(string: "bestone://album")!

    let directory: URL
    var snapshotURL: URL { directory.appendingPathComponent("widget.json") }
    var photoURL: URL { directory.appendingPathComponent("widget-photo.jpg") }

    static var shared: WidgetFiles? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupID).map(WidgetFiles.init)
    }

    func load() -> WidgetSnapshot {
        (try? Data(contentsOf: snapshotURL)).flatMap { try? JSONDecoder().decode(WidgetSnapshot.self, from: $0) } ?? WidgetSnapshot()
    }

    /// photo が nil なら、前の写真も必ず消す
    func save(_ snapshot: WidgetSnapshot, photo: Data?) throws {
        if let photo {
            try photo.write(to: photoURL, options: .atomic)
        } else if FileManager.default.fileExists(atPath: photoURL.path) {
            try FileManager.default.removeItem(at: photoURL)
        }
        try JSONEncoder().encode(snapshot).write(to: snapshotURL, options: .atomic)
    }
}
