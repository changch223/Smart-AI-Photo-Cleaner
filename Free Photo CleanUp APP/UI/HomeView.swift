//
//  HomeView.swift
//  Free Photo CleanUp APP
//

import SwiftUI
import GoogleMobileAds

struct HomeView: View {
    @EnvironmentObject private var engine: ScanEngine
    @EnvironmentObject private var access: PhotoAccess
    @EnvironmentObject private var purchase: PurchaseManager
    @EnvironmentObject private var router: Router

    private static let bannerHeight: CGFloat = portraitAnchoredAdaptiveBanner(width: UIScreen.main.bounds.width).size.height

    @State private var appearedAt = Date()
    @State private var loggedFirstResult = false

    private var totalResults: Int {
        CleanupKind.allCases.reduce(0) { $0 + engine.summary(for: $1).count }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                hero
                ForEach(CleanupKind.allCases, id: \.self) { kind in
                    ResultCard(icon: kind.icon,
                               tint: kind.tint,
                               title: kind.title,
                               subtitle: engine.subtitle(for: kind),
                               enabled: engine.summary(for: kind).count > 0) {
                        router.push(kind.route)
                    }
                }
                if engine.phase == .scanning && totalResults > 0 {
                    footnote(L("home_scan_hint"))
                }
                if CleanupStats.totalFreedBytes > 0 {
                    footnote(L("home_total_freed", ByteFormat.string(CleanupStats.totalFreedBytes)))
                }
                if access.isLimited { limitedNotice }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(Color.appBackground)
        .navigationTitle(L("home_title"))
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { router.push(.settings) } label: {
                    Image(systemName: "gearshape")
                        .frame(minWidth: 44, minHeight: 44)
                }
                .accessibilityLabel(L("settings_title"))
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !purchase.isAdFree, !Log.storeShots {
                BannerAdView(adUnitID: "ca-app-pub-9275380963550837/9201898058")
                    .frame(width: UIScreen.main.bounds.width, height: Self.bannerHeight)
                    .clipped()
                    .background(Color.appBackground)
            }
        }
        .onAppear { appearedAt = Date() }
        .onChange(of: totalResults) { old, new in
            if !loggedFirstResult, engine.phase == .scanning, old == 0, new > 0 {
                loggedFirstResult = true
                Analytics.log("first_result_shown", ["seconds": Int(Date().timeIntervalSince(appearedAt))])
            }
        }
    }

    // MARK: - Hero

    private var hero: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("home_reclaimable"))
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
            Text(ByteFormat.string(engine.reclaimableBytes))
                .font(.system(.largeTitle, design: .rounded).weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Color.brand)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            switch engine.phase {
            case .scanning:
                Text(L("home_scanning_progress", engine.libraryCount, engine.scannedCount))
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
                ProgressView(value: min(1, Double(engine.scannedCount) / Double(max(engine.libraryCount, 1))))
                    .tint(.brand)
            case .finished:
                Text(L("home_scan_done"))
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
            case .idle:
                EmptyView()
            }
            if engine.newSinceLastScan > 0 {
                Text(L("home_new_since", engine.newSinceLastScan))
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(padding: 18)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Pieces

    private func footnote(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Color.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 2)
    }

    private var limitedNotice: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(L("home_limited_title"), systemImage: "exclamationmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.caution)
            Button(L("home_limited_change")) { access.presentLimitedPicker() }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.cautionSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
