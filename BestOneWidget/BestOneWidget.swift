//
//  BestOneWidget.swift
//  ホーム画面とロック画面のウィジェット
//

import SwiftUI
import UIKit
import WidgetKit

struct GameEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    let photo: UIImage?
}

struct GameProvider: TimelineProvider {
    let needsPhoto: Bool

    private func entry(_ date: Date) -> GameEntry {
        guard let files = WidgetFiles.shared else { return GameEntry(date: date, snapshot: WidgetSnapshot(), photo: nil) }
        let snapshot = files.load()
        let photo = needsPhoto && snapshot.photoID != nil ? UIImage(contentsOfFile: files.photoURL.path) : nil
        return GameEntry(date: date, snapshot: snapshot, photo: photo)
    }

    func placeholder(in context: Context) -> GameEntry { GameEntry(date: Date(), snapshot: WidgetSnapshot(), photo: nil) }
    func getSnapshot(in context: Context, completion: @escaping (GameEntry) -> Void) { completion(entry(Date())) }

    /// 日付が変わるたびに「今日は遊んだか」「今月の日数」を数え直す
    func getTimeline(in context: Context, completion: @escaping (Timeline<GameEntry>) -> Void) {
        let now = entry(Date())
        let today = Calendar.current.startOfDay(for: now.date)
        let midnights = (1...7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: today) }
        completion(Timeline(entries: [now] + midnights.map { GameEntry(date: $0, snapshot: now.snapshot, photo: now.photo) },
                            policy: .atEnd))
    }
}

struct PackWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: GameEntry

    private var size: PackWidgetContent.Size {
        switch family {
        case .systemMedium: return .medium
        case .accessoryCircular: return .circle
        case .accessoryRectangular: return .rectangle
        default: return .small
        }
    }

    var body: some View {
        PackWidgetContent(size: size, snapshot: entry.snapshot, date: entry.date)
            .containerBackground(for: .widget) {
                if size == .circle { AccessoryWidgetBackground() } else { WidgetColor.brand }
            }
            .widgetURL(WidgetFiles.packURL)
    }
}

struct PackWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PackWidget", provider: GameProvider(needsPhoto: false)) { PackWidgetView(entry: $0) }
            .configurationDisplayName(WL("widget_pack"))
            .description(WL("widget_pack_description"))
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

struct PhotoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PhotoWidget", provider: GameProvider(needsPhoto: true)) { entry in
            PhotoWidgetContent(snapshot: entry.snapshot, photo: entry.photo)
                .containerBackground(for: .widget) { WidgetColor.brand }
                .widgetURL(WidgetFiles.albumURL)
        }
        .configurationDisplayName(WL("widget_album"))
        .description(WL("widget_album_description"))
        .supportedFamilies([.systemSmall, .systemLarge])
        .contentMarginsDisabled()
    }
}

@main
struct BestOneWidgetBundle: WidgetBundle {
    var body: some Widget {
        PackWidget()
        PhotoWidget()
    }
}
