//
//  AppLink.swift
//  Free Photo CleanUp APP
//
//  共有画像に付けるストアのリンクと QR コード。
//  種類ごとの名前（ct）で、どの画像から来たかを App Store Connect の「キャンペーン」で数える。
//  リンクに入るのは画像の種類だけで、送った人が分かる情報は入らない
//

import CoreImage.CIFilterBuiltins
import UIKit

enum AppLink {
    static let review = URL(string: "https://apps.apple.com/app/id6749556382?action=write-review")!
    static let support = URL(string: "https://changch223.github.io/Smart-AI-Photo-Cleaner/")!

    enum Source: String, CaseIterable { case ask, winner, calendar, result }

    static func store(_ source: Source) -> URL {
        URL(string: "https://apps.apple.com/app/apple-store/id6749556382?pt=127727878&ct=\(source.rawValue)&mt=8")!
    }

    /// 画像と一緒に送る文
    static func message(_ caption: String, _ source: Source) -> String { "\(caption)\n\(store(source).absoluteString)" }

    /// 1 マス = 10 px。余白は付けない（描く側で付ける）
    static func qr(_ url: URL) -> UIImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(url.absoluteString.utf8)
        f.correctionLevel = "M"
        guard let o = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cg = CIContext().createCGImage(o, from: o.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
