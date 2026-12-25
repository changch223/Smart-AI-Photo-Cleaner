//
//  TasteModel.swift
//  Free Photo CleanUp APP
//
//  選んだ写真から「鮮明さ」と「表情」のどちらを大事にするかを覚える（端末内だけ・純粋なロジック）
//

import Foundation

struct ShotMeasure: Equatable {
    let id: String
    let sharp: Double      // 組の中で 0〜1 に正規化
    let face: Double       // 0〜1。顔がなければ 0
    var area = 0
    var created = Date.distantPast

    /// 点数が同じなら、画素数の多い方、新しい方の順
    static func best(_ all: [ShotMeasure], faceWeight w: Double) -> ShotMeasure? {
        func score(_ m: ShotMeasure) -> Double { (1 - w) * m.sharp + w * m.face }
        return all.min { a, b in
            let sa = score(a), sb = score(b)
            if sa != sb { return sa > sb }
            if a.area != b.area { return a.area > b.area }
            if a.created != b.created { return a.created > b.created }
            return a.id < b.id
        }
    }
}

struct TasteModel: Codable, Equatable {
    struct Entry: Codable, Equatable {
        let standardHit: Bool   // 最初の判定（半分ずつ）なら一致したか
        let learnedHit: Bool    // 覚えた割合なら一致したか
    }

    static let standard = 0.5
    static let range = 0.2...0.8
    static let step = 0.05
    static let window = 60
    static let minimumToJudge = 20

    private(set) var faceWeight = TasteModel.standard
    private(set) var log: [Entry] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let w = try c.decodeIfPresent(Double.self, forKey: .faceWeight) ?? Self.standard
        faceWeight = min(max(w, Self.range.lowerBound), Self.range.upperBound)
        log = try c.decodeIfPresent([Entry].self, forKey: .log) ?? []
    }

    /// 覚えた割合で一致が増えなければ、最初の判定に戻す（記録は続け、良くなればまた使う）
    var isPaused: Bool {
        log.count >= Self.minimumToJudge && abs(faceWeight - Self.standard) > 0.001
            && log.filter(\.learnedHit).count <= log.filter(\.standardHit).count
    }
    var effectiveWeight: Double { isPaused ? Self.standard : faceWeight }

    /// 顔が写っていて、全部の写真を測れた組だけから学ぶ
    mutating func learn(_ measures: [ShotMeasure], pick: String) {
        guard measures.count >= 2, measures.contains(where: { $0.face > 0 }),
              let mine = measures.first(where: { $0.id == pick }),
              let standard = ShotMeasure.best(measures, faceWeight: Self.standard),
              let learned = ShotMeasure.best(measures, faceWeight: faceWeight) else { return }
        log.append(Entry(standardHit: standard.id == pick, learnedHit: learned.id == pick))
        if log.count > Self.window { log.removeFirst(log.count - Self.window) }
        guard learned.id != pick else { return }
        // 選んだ写真が、AI の推しより何で勝っていたか
        let difference = (mine.face - learned.face) - (mine.sharp - learned.sharp)
        let next = faceWeight + Self.step * min(max(difference, -1), 1)
        faceWeight = min(max(next, Self.range.lowerBound), Self.range.upperBound)
    }
}
