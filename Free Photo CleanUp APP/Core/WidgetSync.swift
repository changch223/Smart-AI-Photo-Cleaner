//
//  WidgetSync.swift
//  Free Photo CleanUp APP
//
//  ウィジェットに渡す情報を書き出す。写真は、設定でオンにしたときだけ縮小して渡す
//

import Foundation
import UIKit
import WidgetKit

@MainActor
enum WidgetSync {
    private static let photoKey = "WidgetSync.showsPhoto"
    private static var last: WidgetSnapshot?
    private static var task: Task<Void, Never>?
    private static var needsRun = false

    static var showsPhoto: Bool {
        get { UserDefaults.standard.bool(forKey: photoKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: photoKey)
            refresh()
        }
    }

    /// 続けて呼ばれても 1 件ずつ処理し、最後は必ず最新の状態を書く
    static func refresh() {
        needsRun = true
        guard task == nil else { return }
        task = Task {
            while needsRun {
                needsRun = false
                await run()
            }
            task = nil
        }
    }

    /// 今月の 1 枚 → 直近の月の 1 枚 → アルバムの最新の写真
    static func photo(in data: GameData, missing: Set<String>, now: Date) -> (id: String, month: String?)? {
        let winners = data.winners.filter { !missing.contains($0.value) && $0.key <= DayKey.month(now) }
        if let key = winners.keys.max(), let id = winners[key] { return (id, key) }
        return data.album.filter { !missing.contains($0.id) }.max { $0.chosenAt < $1.chosenAt }.map { ($0.id, nil) }
    }

    private static func run() async {
        guard let files = WidgetFiles.shared else { return }
        if last == nil { last = files.load() }   // 起動直後に写真を読めなくても、前に渡した写真を使い続ける
        let store = GameStore.shared
        await store.refreshMissing()
        let data = store.data
        var next = WidgetSnapshot(playedDays: data.playedDays,
                                  albumCount: data.album.filter { !store.missing.contains($0.id) }.count)
        var jpeg: Data?
        if showsPhoto, let photo = photo(in: data, missing: store.missing, now: Date()) {
            let edited = PhotoImageLoader.shared.asset(for: photo.id)?.modificationDate
            if photo.id == last?.photoID, edited == last?.photoEdited {
                jpeg = try? Data(contentsOf: files.photoURL)
            }
            if jpeg == nil {
                jpeg = await PhotoImageLoader.shared.image(for: photo.id, targetSize: CGSize(width: 600, height: 600), useCache: false)?
                    .jpegData(compressionQuality: 0.8)
            }
            if jpeg != nil {
                next.photoID = photo.id
                next.photoMonth = photo.month
                next.photoEdited = edited
            }
        }
        // 読み込みの間にオフにされたら、写真を書かずにやり直す
        if jpeg != nil, !showsPhoto { needsRun = true; return }
        guard next != last else { return }
        do {
            try files.save(next, photo: jpeg)
            last = next
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            Log.ui("widget save failed: \(error.localizedDescription)")
        }
    }
}
