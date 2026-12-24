//
//  PhotoUtils.swift
//  Free Photo CleanUp APP
//
//  Created by chang chiawei on 2025-07-30.
//

import Foundation
import UIKit
import Vision
import CoreML

let model = try! VNCoreMLModel(for: Resnet50Headless(configuration: MLModelConfiguration()).model)

/// continuation を必ず 1 回だけ resume する（Vision が completion を呼んだ上で perform も throw する場合に備える）
private final class ResumeOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<[Float]?, Never>?

    init(_ continuation: CheckedContinuation<[Float]?, Never>) { self.continuation = continuation }

    func resume(_ value: [Float]?) {
        lock.lock()
        let c = continuation
        continuation = nil
        lock.unlock()
        c?.resume(returning: value)
    }
}

// 產生 embedding（單張圖）
func extractEmbedding(from image: UIImage) async -> [Float]? {
    await withCheckedContinuation { continuation in
        let once = ResumeOnce(continuation)
        guard let ciImage = CIImage(image: image) else {
            once.resume(nil)
            return
        }
        let handler = VNImageRequestHandler(ciImage: ciImage, options: [:])
        let request = VNCoreMLRequest(model: model) { req, _ in
            if let obs = req.results?.first as? VNCoreMLFeatureValueObservation,
               let arr = obs.featureValue.multiArrayValue {
                let floats = (0..<arr.count).map { Float(truncating: arr[$0]) }
                once.resume(floats)
            } else {
                once.resume(nil)
            }
        }
        do {
            try handler.perform([request])
            // completion は perform 中に同期で呼ばれる。呼ばれなかった場合の保険（2 回目は無視される）
            once.resume(nil)
        } catch {
            Log.scan("embedding inference error: \(error.localizedDescription)")
            once.resume(nil)
        }
    }
}
