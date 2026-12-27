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
    @EnvironmentObject private var game: GameStore
    @ObservedObject private var openAd = AppOpenAdManager.shared

    private static let bannerHeight: CGFloat = portraitAnchoredAdaptiveBanner(width: UIScreen.main.bounds.width).size.height

    @State private var appearedAt = Date()
    @State private var loggedFirstResult = false

    private var totalResults: Int {
        CleanupKind.allCases.reduce(0) { $0 + engine.summary(for: $1).count }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                packCard
                if let month = game.data.dueFinal(now: Date(), missing: game.missing) {
                    ResultCard(icon: "crown", tint: .caution, title: L("final_card", DayKey.monthTitle(month)),
                               subtitle: L("final_card_sub", min(game.liveIDs(inMonth: month).count, Tournament.maxEntries))) {
                        router.push(.final(month: month))
                    }
                }
                ResultCard(icon: "book.closed", tint: .brand, title: L("album_title"),
                           subtitle: game.data.album.isEmpty ? L("album_card_empty") : L("album_card_days", game.data.daysPlayed(inMonthOf: Date()))) {
                    router.push(.album)
                }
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
            if !purchase.isAdFree, !Log.storeShots, !openAd.isCovering {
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

    // MARK: - 今日のパック

    private var packCard: some View {
        let hasSimilar = !PackLogic.similarRounds(groups: engine.similarGroups, judged: game.data.judged.union(game.skipped), limit: 1).isEmpty
        let playedToday = game.data.playedDays.contains(GameData.dayKey(Date()))
        return Button { router.push(.pack) } label: {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    CatIllustration(awake: false)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .rotationEffect(.degrees(-3))
                    CatIllustration()
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .rotationEffect(.degrees(3))
                }
                .frame(height: 128)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("pack_question"))
                        .font(.system(.title, design: .rounded).weight(.bold))
                    Text(hasSimilar ? L("home_pack_similar") : L("home_pack_memory"))
                        .font(.subheadline)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Text(playedToday ? L("result_again") : L("pack_play"))
                    .font(.headline)
                    .foregroundStyle(Color.brand)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Color.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .foregroundStyle(Color.onBrand)
            .padding(18)
            .background(Color.brand, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(PressScaleStyle())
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
            if engine.summary(for: .videos).count > 0 {
                Text(L("home_videos_extra", ByteFormat.string(engine.summary(for: .videos).bytes)))
                    .font(.footnote)
                    .foregroundStyle(Color.secondary)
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
