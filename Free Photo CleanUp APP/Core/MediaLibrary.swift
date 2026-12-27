//
//  MediaLibrary.swift
//  Free Photo CleanUp APP
//

import Foundation
import Photos
import PhotosUI
import UIKit
import SwiftUI

enum AssetSize {
    static func bytes(of asset: PHAsset) -> Int64 {
        var total: Int64 = 0
        for r in PHAssetResource.assetResources(for: asset) {
            if let n = r.value(forKey: "fileSize") as? NSNumber {
                total += n.int64Value
            }
        }
        return total
    }
}

final class PhotoImageLoader {
    static let shared = PhotoImageLoader()

    private let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 300
        c.totalCostLimit = 64 * 1024 * 1024
        return c
    }()
    private let manager = PHCachingImageManager()

    func asset(for id: String) -> PHAsset? {
        PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject
    }

    /// 通信しなくても、対戦画面に十分な大きさで表示できるか。結果はキャッシュしない
    func isLocal(_ id: String) async -> Bool { await isLocal(id, timeout: 1) }

    /// 返事がないときは timeout 秒で「端末にない」とみなし、要求を取り消す
    private func isLocal(_ id: String, timeout: TimeInterval) async -> Bool {
        guard let asset = asset(for: id) else { return false }
        let side = 1000
        let opts = PHImageRequestOptions()
        opts.deliveryMode = .highQualityFormat
        opts.resizeMode = .fast
        opts.isNetworkAccessAllowed = false
        let state = RequestState()
        return await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            let reqID = manager.requestImage(for: asset, targetSize: CGSize(width: side, height: side), contentMode: .aspectFit, options: opts) { img, info in
                let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if degraded, info?[PHImageErrorKey] == nil { return }
                guard state.claim() else { return }
                let needed = CGFloat(min(side, max(asset.pixelWidth, asset.pixelHeight))) * 0.8
                let got = img.map { max($0.size.width, $0.size.height) * $0.scale } ?? 0
                cont.resume(returning: got >= needed)
            }
            state.setRequestID(reqID, manager: manager)
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                guard state.claim() else { return }
                state.cancel()
                cont.resume(returning: false)
            }
        }
    }

    func image(for id: String,
               targetSize: CGSize,
               contentMode: PHImageContentMode = .aspectFill,
               allowNetwork: Bool = true,
               useCache: Bool = true) async -> UIImage? {
        let key = "\(id)|\(Int(targetSize.width))x\(Int(targetSize.height))|\(contentMode.rawValue)\(allowNetwork ? "" : "|local")" as NSString
        if useCache, let hit = cache.object(forKey: key) { return hit }
        guard let asset = asset(for: id) else { return nil }

        let opts = PHImageRequestOptions()
        opts.isSynchronous = false
        opts.deliveryMode = .highQualityFormat
        opts.resizeMode = .fast
        opts.isNetworkAccessAllowed = allowNetwork

        let state = RequestState()
        let result: UIImage? = await withTaskCancellationHandler {
            await withCheckedContinuation { (cont: CheckedContinuation<UIImage?, Never>) in
                let reqID = manager.requestImage(for: asset, targetSize: targetSize, contentMode: contentMode, options: opts) { img, info in
                    let cancelled = (info?[PHImageCancelledKey] as? Bool) ?? false
                    let errored = info?[PHImageErrorKey] != nil
                    let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                    if cancelled || errored {
                        if state.claim() { cont.resume(returning: nil) }
                    } else if !degraded {
                        if state.claim() { cont.resume(returning: img) }
                    }
                }
                state.setRequestID(reqID, manager: manager)
                if Task.isCancelled, state.claim() { cont.resume(returning: nil) }
                // 端末内だけの読み込みは、返事がないまま待ち続けない
                if !allowNetwork {
                    DispatchQueue.global().asyncAfter(deadline: .now() + 10) {
                        guard state.claim() else { return }
                        state.cancel()
                        cont.resume(returning: nil)
                    }
                }
            }
        } onCancel: {
            state.cancel()
        }
        if let result {
            cache.setObject(result, forKey: key, cost: Int(result.size.width * result.size.height * result.scale * result.scale * 4))
        }
        return result
    }
}

/// 確保 continuation 只 resume 一次，並支援取消
private final class RequestState: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    private var requestID: PHImageRequestID?
    private var manager: PHImageManager?
    private var cancelRequested = false

    func claim() -> Bool {
        lock.lock(); defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }

    func setRequestID(_ id: PHImageRequestID, manager: PHImageManager) {
        lock.lock()
        requestID = id
        self.manager = manager
        let shouldCancel = cancelRequested
        lock.unlock()
        if shouldCancel { manager.cancelImageRequest(id) }
    }

    func cancel() {
        lock.lock()
        cancelRequested = true
        let id = requestID, m = manager
        lock.unlock()
        if let id, let m { m.cancelImageRequest(id) }
    }
}

@MainActor
final class PhotoAccess: ObservableObject {
    @Published private(set) var status: PHAuthorizationStatus {
        didSet { if status != oldValue { Log.photos("authorization \(oldValue.rawValue) -> \(status.rawValue)") } }
    }

    init() {
        status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        Log.photos("authorization at launch: \(status.rawValue)")
    }

    var canRead: Bool { status == .authorized || status == .limited }
    var isLimited: Bool { status == .limited }

    func request() async {
        let s = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        status = s
    }

    func refresh() {
        status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    func presentLimitedPicker() {
        guard let vc = UIApplication.shared.topMostVisibleViewController() else { return }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: vc)
    }
}
