//
//  PurchaseManager.swift
//  Free Photo CleanUp APP
//

import Foundation
import StoreKit

@MainActor
final class PurchaseManager: ObservableObject {
    static let shared = PurchaseManager()
    static let removeAdsProductID = "CHIA.FreePhotoCleanUp.removeads"
    /// アルバムの表紙と結果カードの柄（1 つの買い切りで全部使える）
    static let themesProductID = "CHIA.FreePhotoCleanUp.themes"
    private static let themesKey = "PurchaseManager.ownsThemes"
    private static let adFreeKey = "PurchaseManager.isAdFree"

    @Published private(set) var isAdFree: Bool
    @Published private(set) var ownsThemes: Bool
    @Published private(set) var product: Product?
    @Published private(set) var themesProduct: Product?
    @Published private(set) var isWorking = false

    private var updatesTask: Task<Void, Never>?
    /// entitlement の再取得は直列化し、購入/更新の結果（より新しい情報）を古い取得結果で上書きしない
    private var refreshTask: Task<Void, Never>?
    private var stateVersions: [String: Int] = [:]   // 商品ごと。片方の更新で、もう片方の取得結果を捨てない

    private init() {
        isAdFree = UserDefaults.standard.bool(forKey: Self.adFreeKey)
        ownsThemes = UserDefaults.standard.bool(forKey: Self.themesKey)
        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                await self?.handle(result)
            }
        }
        Task { [weak self] in await self?.refreshEntitlements() }
    }

    func loadProduct() async {
        do {
            let products = try await Product.products(for: [Self.removeAdsProductID, Self.themesProductID])
            product = products.first { $0.id == Self.removeAdsProductID }
            themesProduct = products.first { $0.id == Self.themesProductID }
            Log.purchase("product loaded: \(product != nil ? "available" : "not found") themes: \(themesProduct != nil ? "available" : "not found")")
        } catch {
            Log.purchase("product load failed: \(error.localizedDescription)")
        }
    }

    func purchase(_ id: String = PurchaseManager.removeAdsProductID) async -> Bool {
        func current() -> Product? { id == Self.themesProductID ? themesProduct : product }
        if current() == nil { await loadProduct() }
        guard let product = current(), !isWorking else { return false }
        isWorking = true
        defer { isWorking = false }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                guard case .verified(let transaction) = verification else {
                    ReviewPrompt.noteTrouble()
                    return false
                }
                if transaction.revocationDate == nil {
                    setOwned(transaction.productID, true, source: "purchase", authoritative: true)
                }
                await transaction.finish()
                Analytics.log("purchase_success")
                return transaction.productID == id && transaction.revocationDate == nil
            case .userCancelled:
                Log.purchase("purchase: user cancelled")
                return false
            case .pending:
                Log.purchase("purchase: pending")
                return false
            @unknown default:
                return false
            }
        } catch {
            Log.purchase("purchase failed: \(error.localizedDescription)")
            ReviewPrompt.noteTrouble()
            return false
        }
    }

    func restore() async {
        isWorking = true
        defer { isWorking = false }
        try? await AppStore.sync()
        await refreshEntitlements()
    }

    // MARK: - Private

    private func handle(_ result: VerificationResult<Transaction>) async {
        guard case .verified(let transaction) = result else { return }
        setOwned(transaction.productID, transaction.revocationDate == nil, source: "transaction update", authoritative: true)
        await transaction.finish()
    }

    /// 前回の取得が終わってから 1 件ずつ実行する
    private func refreshEntitlements() async {
        let previous = refreshTask
        let task = Task { @MainActor [weak self] in
            await previous?.value
            await self?.refreshOnce()
        }
        refreshTask = task
        await task.value
    }

    private func refreshOnce() async {
        let versionsAtStart = stateVersions
        var found = Set<String>()
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, t.revocationDate == nil { found.insert(t.productID) }
        }
        for id in [Self.removeAdsProductID, Self.themesProductID] {
            guard Self.isCurrent(id, versionsAtStart, stateVersions) else {
                Log.purchase("entitlement refresh discarded for \(id) (newer purchase/update result exists)")
                continue
            }
            setOwned(id, found.contains(id), source: "entitlements", authoritative: false)
        }
    }

    nonisolated static func isCurrent(_ id: String, _ start: [String: Int], _ now: [String: Int]) -> Bool { start[id] == now[id] }

    private func setOwned(_ id: String, _ value: Bool, source: String, authoritative: Bool) {
        if authoritative { stateVersions[id, default: 0] += 1 }
        switch id {
        case Self.removeAdsProductID:
            if isAdFree != value { Log.purchase("adFree \(isAdFree) -> \(value) (\(source))") }
            isAdFree = value
            UserDefaults.standard.set(value, forKey: Self.adFreeKey)
        case Self.themesProductID:
            if ownsThemes != value { Log.purchase("themes \(ownsThemes) -> \(value) (\(source))") }
            ownsThemes = value
            UserDefaults.standard.set(value, forKey: Self.themesKey)
        default: break
        }
    }
}
