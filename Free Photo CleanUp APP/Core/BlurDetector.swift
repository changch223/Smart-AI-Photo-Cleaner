//
//  BlurDetector.swift
//  Free Photo CleanUp APP
//

import Foundation
import CoreImage
import CoreGraphics
import Accelerate
#if canImport(UIKit)
import UIKit
#endif

enum BlurDetector {
    /// ぼやけ判定のしきい値。
    /// NOTE: デスクトップのサンプル画像（実写 + 人工ぼかし）で較正した値。
    /// 実機では 診断画面の「ぼやけインスペクタ」で実写真の値を見て、必ず再確認すること。
    ///
    /// 判定は「スケール比」: 224px での 3x3 ラプラシアン分散 ÷ 112px 版の分散。
    /// 分散の絶対値は被写体（空・壁など）で大きく変わるが、比はぼかしに対してだけ下がる。
    /// 較正結果: シャープ原画 0.45〜1.14 / σ4 0.17〜0.43 / σ8 0.10〜0.16（σ は 1500px 上）。
    struct Thresholds {
        /// scaleRatio がこれ未満ならぼやけ候補
        static let scaleRatioThreshold: Float = 0.35
        /// 候補でも、224px 分散がこれ以上なら（細部が十分ある）シャープ扱い
        static let varianceCeiling: Float = 500
        /// 分散がこれ未満（ほぼ無地）は比が不安定なので判定しない
        static let varianceFloor: Float = 0.5
        /// 統計から除外する外周ピクセル数
        static let borderExcluded = 2
        /// 解析前のガウスぼかし半径（ノイズ抑制）
        static let gaussianRadius: CGFloat = 0.5
        /// 解析サイズ（正方）
        static let side = 224
        /// 入力画像の短辺がこれ未満なら判定しない。
        /// 小さいサムネイルを 224px に引き伸ばすと高周波が消え、鮮明な写真まで「ぼやけ」になるため
        static let minInputSide = 200
    }

    struct Metrics {
        /// 224px のラプラシアン分散（銳利度スコア）
        var variance: Float
        /// 112px のラプラシアン分散
        var halfVariance: Float
        /// 入力画像の短辺（px）
        var inputMinSide: Int = Thresholds.side
        var scaleRatio: Float { halfVariance > 0 ? variance / halfVariance : 0 }
    }

    private static let ciContext: CIContext = {
        let opts: [CIContextOption: Any] = [
            .workingColorSpace: NSNull(),
            .outputColorSpace: NSNull()
        ]
        return CIContext(options: opts)
    }()

    /// しきい値による判定（純粋関数）。迷ったら「ぼやけていない」を返す
    static func isBlurry(_ m: Metrics) -> Bool {
        m.inputMinSide >= Thresholds.minInputSide
            && m.variance >= Thresholds.varianceFloor
            && m.variance < Thresholds.varianceCeiling
            && m.scaleRatio < Thresholds.scaleRatioThreshold
    }

    #if canImport(UIKit)
    /// 回傳是否模糊與 Laplacian 變異數（作為銳利度分數）；失敗回傳 nil
    static func analyze(_ image: UIImage) -> (isBlurry: Bool, variance: Float)? {
        guard let cg = image.cgImage, let m = measure(cg) else { return nil }
        return (isBlurry(m), m.variance)
    }
    #endif

    /// 224px と 112px のラプラシアン分散。失敗は nil
    static func measure(_ srcCG: CGImage) -> Metrics? {
        guard srcCG.width > 0, srcCG.height > 0,
              let full = laplacianVariance(srcCG, side: Thresholds.side),
              let half = laplacianVariance(srcCG, side: Thresholds.side / 2) else { return nil }
        return Metrics(variance: full, halfVariance: half, inputMinSide: min(srcCG.width, srcCG.height))
    }

    /// side x side にリサイズしたグレー画像の 3x3 ラプラシアン応答（正の部分）の分散
    private static func laplacianVariance(_ srcCG: CGImage, side: Int) -> Float? {
        let targetW = CGFloat(side)
        let rect = CGRect(x: 0, y: 0, width: side, height: side)
        let ciIn = CIImage(cgImage: srcCG)
        let sx = targetW / CGFloat(srcCG.width)
        let sy = targetW / CGFloat(srcCG.height)
        // clampedToExtent: 外周でぼかし/畳み込みが透明(alpha 0)を拾わないようにする
        let scaled = ciIn.transformed(by: CGAffineTransform(scaleX: sx, y: sy)).clampedToExtent()
        let gray = scaled.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
        let blurred = gray.applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: Thresholds.gaussianRadius])

        let weights: [CGFloat] = [-1, -1, -1, -1, 8, -1, -1, -1, -1]
        guard let convolved = CIFilter(
            name: "CIConvolution3X3",
            parameters: [
                kCIInputImageKey: blurred,
                "inputWeights": CIVector(values: weights, count: 9),
                "inputBias": 0
            ]
        )?.outputImage else { return nil }

        // カーネル合計 0 → alpha も 0 になるので、crop 後に alpha を 1 に固定する
        let finalImage = convolved.cropped(to: rect).settingAlphaOne(in: rect)
        guard let outCG = ciContext.createCGImage(finalImage, from: rect) else { return nil }

        let width = outCG.width, height = outCG.height
        let bytesPerRow = width * 4
        var buf = [UInt8](repeating: 0, count: bytesPerRow * height)
        let drawn: Bool = buf.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(
                data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: bytesPerRow, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            ctx.draw(outCG, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }

        // 外周を除いた内側のみを統計対象にする
        let b = Thresholds.borderExcluded
        let iw = width - 2 * b, ih = height - 2 * b
        guard iw > 0, ih > 0 else { return nil }
        var lap = [Float](repeating: 0, count: iw * ih)
        var k = 0
        for y in b..<(height - b) {
            let row = y * bytesPerRow
            for x in b..<(width - b) {
                lap[k] = Float(buf[row + x * 4]); k += 1
            }
        }
        let count = lap.count

        var mean: Float = 0, meanSquares: Float = 0
        vDSP_meanv(lap, 1, &mean, vDSP_Length(count))
        vDSP_measqv(lap, 1, &meanSquares, vDSP_Length(count))
        return max(0, meanSquares - mean * mean)
    }
}
