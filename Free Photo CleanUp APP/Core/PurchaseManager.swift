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
    private static let adFreeKey = "PurchaseManager.isAdFree"

    @Published private(set) var isAdFree: Bool
    @Published private(set) var product: Product?
    @Published private(set) var isWorking = false

    private var updatesTask: Task<Void, Never>?
    /// entitlement の再取得は直列化し、購入/更新の結果（より新しい情報）を古い取得結果で上書きしない
    private var refreshTask: Task<Void, Never>?
    private var stateVersion = 0

    private init() {
        isAdFree = UserDefaults.standard.bool(forKey: Self.adFreeKey)
        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                await self?.handle(result)
            }
        }
        Task { [weak self] in await self?.refreshEntitlements() }
    }

    func loadProduct() async {
        do {
            let products = try await Product.products(for: [Self.removeAdsProductID])
            product = products.first
            Log.purchase("product loaded: \(product != nil ? "available" : "not found")")
        } catch {
            product = nil
            Log.purchase("product load failed: \(error.localizedDescription)")
        }
    }

    func purchase() async -> Bool {
        if product == nil { await loadProduct() }
        guard let product else { return false }
        isWorking = true
        defer { isWorking = false }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                guard case .verified(let transaction) = verification else { return false }
                if transaction.productID == Self.removeAdsProductID, transaction.revocationDate == nil {
                    setAdFree(true, source: "purchase", authoritative: true)
                }
                await transaction.finish()
                Analytics.log("purchase_success")
                return isAdFree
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
        if transaction.productID == Self.removeAdsProductID {
            setAdFree(transaction.revocationDate == nil, source: "transaction update", authoritative: true)
        }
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
        let versionAtStart = stateVersion
        var found = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, t.productID == Self.removeAdsProductID, t.revocationDate == nil {
                found = true
            }
        }
        guard versionAtStart == stateVersion else {
            Log.purchase("entitlement refresh discarded (newer purchase/update result exists)")
            return
        }
        setAdFree(found, source: "entitlements", authoritative: false)
    }

    private func setAdFree(_ value: Bool, source: String, authoritative: Bool) {
        if authoritative { stateVersion += 1 }
        if isAdFree != value { Log.purchase("adFree \(isAdFree) -> \(value) (\(source))") }
        isAdFree = value
        UserDefaults.standard.set(value, forKey: Self.adFreeKey)
    }
}
