//
//  ShareImages.swift
//  Free Photo CleanUp APP
//
//  写真入りの共有画像。写真を読み込んでから描く（ImageRenderer は読み込みを待たない）。
//  描き直した画像なので、撮影場所などの情報は入らない
//

import SwiftUI

enum SharePhotos {
    static func load(_ ids: [String], side: CGFloat) async -> [String: UIImage] {
        var out: [String: UIImage] = [:]
        for id in ids {
            if Task.isCancelled { break }
            out[id] = await PhotoImageLoader.shared.image(for: id, targetSize: CGSize(width: side, height: side))
        }
        return out
    }

    @MainActor static func render(_ view: some View, scale: CGFloat) -> Image? {
        let r = ImageRenderer(content: view.environment(\.dynamicTypeSize, .large).environment(\.colorScheme, .light))
        r.scale = scale
        return r.uiImage.map { Image(uiImage: $0) }
    }
}

/// 共有画像の下の段。アプリ名と、ストアが開く QR コード
struct ShareFooter: View {
    let source: AppLink.Source
    var showsLink = true

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: ShareCard.appName).font(.system(size: 14, weight: .bold))
                if showsLink { Text(L("share_try")).font(.system(size: 13, weight: .medium)) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if showsLink, let qr = AppLink.qr(AppLink.store(source)) {
                Image(uiImage: qr)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 74, height: 74)
                    .padding(8)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
    }
}

// MARK: - 月の 1 枚

struct WinnerCard: View {
    let month: String
    let photo: UIImage
    let theme: CardTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("final_winner", DayKey.monthTitle(month))).font(.system(size: 28, weight: .bold, design: .rounded))
            Color.black.opacity(0.15)
                .frame(width: 324, height: 324)
                .overlay { Image(uiImage: photo).resizable().scaledToFit() }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            ShareFooter(source: .winner)
        }
        .modifier(ThemedCard(theme: theme, radius: 0))
        .frame(width: 360)
    }
}

// MARK: - 友だちに聞く

struct AskCard: View {
    let a: UIImage
    let b: UIImage
    let theme: CardTheme
    var showsLink = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("ask_question")).font(.system(size: 30, weight: .bold, design: .rounded))
            HStack(alignment: .top, spacing: 12) {
                option(a, "A")
                option(b, "B")
            }
            Text(L("ask_reply")).font(.system(size: 17, weight: .medium))
            ShareFooter(source: .ask, showsLink: showsLink)
        }
        .modifier(ThemedCard(theme: theme, radius: 0))
        .frame(width: 360)
    }

    private func option(_ image: UIImage, _ name: String) -> some View {
        VStack(spacing: 6) {
            Color.black.opacity(0.15)
                .frame(width: 156, height: 208)
                .overlay { Image(uiImage: image).resizable().scaledToFit() }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            Text(verbatim: name).font(.system(size: 24, weight: .bold, design: .rounded))
        }
    }
}

struct AskFriendView: View {
    let ids: [String]
    @Environment(\.dismiss) private var dismiss
    @AppStorage("AskFriend.showsLink") private var showsLink = true
    @State private var photos: [UIImage] = []
    @State private var image: Image?
    @State private var failed = false

    private var caption: String { "\(L("ask_question")) \(L("ask_reply"))" }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let image {
                        image.resizable().scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                            .frame(maxWidth: 360)
                            .accessibilityLabel(L("ask_question"))
                        Text(L("ask_note"))
                            .font(.subheadline)
                            .foregroundStyle(Color.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Toggle(L("ask_link"), isOn: $showsLink)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .cardSurface(padding: 0)
                            .frame(maxWidth: 460)
                            .onChange(of: showsLink) { draw() }
                        ShareLink(item: image,
                                  message: Text(verbatim: showsLink ? AppLink.message(caption, .ask) : caption),
                                  preview: SharePreview(L("ask_question"), image: image)) {
                            Label(L("ask_send"), systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    } else if failed {
                        Text(L("pack_photo_failed")).foregroundStyle(Color.secondary).padding(.top, 80)
                    } else {
                        ProgressView().padding(.top, 120)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(16)
            }
            .background(Color.appBackground)
            .navigationTitle(L("ask_title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("close")) { dismiss() } }
            }
        }
        .task {
            guard photos.isEmpty else { return }
            let loaded = await SharePhotos.load(ids, side: 700)
            guard !Task.isCancelled else { return }
            photos = ids.compactMap { loaded[$0] }
            draw()
            failed = image == nil
            if failed { ReviewPrompt.noteTrouble() }
        }
    }

    private func draw() {
        guard photos.count == 2 else { return }
        image = SharePhotos.render(AskCard(a: photos[0], b: photos[1], theme: .current, showsLink: showsLink), scale: 3)
    }
}

// MARK: - 年間カレンダー

struct CalendarCard: View {
    let year: Int
    let photos: [Int: UIImage]   // 月 → 写真
    let theme: CardTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("calendar_heading", String(year))).font(.system(size: 28, weight: .bold, design: .rounded))
            Grid(horizontalSpacing: 8, verticalSpacing: 10) {
                ForEach(0..<4, id: \.self) { row in
                    GridRow {
                        ForEach(1...3, id: \.self) { column in
                            let month = row * 3 + column
                            VStack(spacing: 4) {
                                Color.white.opacity(0.2)
                                    .frame(width: 116, height: 116)
                                    .overlay { if let p = photos[month] { Image(uiImage: p).resizable().scaledToFill() } }
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                Text(YearCalendarView.monthName(month)).font(.system(size: 14, weight: .semibold))
                            }
                        }
                    }
                }
            }
            ShareFooter(source: .calendar)
        }
        .modifier(ThemedCard(theme: theme, radius: 0))
        .frame(width: 400)
    }
}

struct YearCalendarView: View {
    @EnvironmentObject private var store: GameStore
    @EnvironmentObject private var router: Router
    @State private var year = Calendar(identifier: .gregorian).component(.year, from: Date())
    @State private var image: Image?
    @State private var failed = false
    @State private var attempt = 0

    private struct Key: Equatable { let year: Int; let winners: [Int: String]; let attempt: Int }

    private var years: [Int] { store.data.album.map { Calendar(identifier: .gregorian).component(.year, from: $0.chosenAt) } }
    private var thisYear: Int { Calendar(identifier: .gregorian).component(.year, from: Date()) }

    private func key(_ month: Int) -> String { String(format: "%04d-%02d", year, month) }

    private var winners: [Int: String] {
        (1...12).reduce(into: [:]) { $0[$1] = store.winner(ofMonth: key($1)) }
    }

    static func monthName(_ month: Int) -> String {
        DayKey.date(ofMonth: String(format: "2026-%02d", month))?.formatted(.dateTime.month(.abbreviated)) ?? "\(month)"
    }

    var body: some View {
        let winners = winners
        ScrollView {
            VStack(spacing: 18) {
                HStack {
                    step("chevron.left", L("calendar_previous"), enabled: year > min(years.min() ?? thisYear, thisYear)) { year -= 1 }
                    Spacer()
                    Text(verbatim: String(year)).font(.system(.title, design: .rounded).weight(.bold))
                    Spacer()
                    step("chevron.right", L("calendar_next"), enabled: year < thisYear) { year += 1 }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 14) {
                    ForEach(1...12, id: \.self) { tile($0, winner: winners[$0]) }
                }
                Text(winners.count == 12 ? L("calendar_done") : L("calendar_progress", winners.count))
                    .font(.subheadline)
                    .foregroundStyle(Color.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if !winners.isEmpty {
                    if let image {
                        ShareLink(item: image,
                                  message: Text(verbatim: AppLink.message(L("calendar_heading", String(year)), .calendar)),
                                  preview: SharePreview(L("calendar_heading", String(year)), image: image)) {
                            Label(L("calendar_share"), systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    } else if failed {
                        Text(L("pack_photo_failed")).font(.footnote).foregroundStyle(Color.secondary)
                        Button(L("try_again")) { attempt += 1 }.buttonStyle(GhostButtonStyle())
                    } else {
                        ProgressView().frame(minHeight: 50)
                    }
                    Text(L("calendar_share_note")).font(.footnote).foregroundStyle(Color.secondary)
                }
            }
            .padding(16)
        }
        .background(Color.appBackground)
        .navigationTitle(L("calendar_title"))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: Key(year: year, winners: winners, attempt: attempt)) {
            image = nil
            failed = false
            guard !winners.isEmpty else { return }
            let loaded = await SharePhotos.load(Array(winners.values), side: 360)
            guard !Task.isCancelled else { return }
            // 決めた月が空白のままの画像は、共有させない
            guard winners.values.allSatisfy({ loaded[$0] != nil }) else {
                failed = true
                ReviewPrompt.noteTrouble()
                return
            }
            image = SharePhotos.render(CalendarCard(year: year, photos: winners.compactMapValues { loaded[$0] }, theme: .current), scale: 3)
            failed = image == nil
        }
    }

    private func step(_ icon: String, _ label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.headline).frame(width: 48, height: 48) }
            .disabled(!enabled)
            .accessibilityLabel(label)
    }

    private func tile(_ month: Int, winner: String?) -> some View {
        let canDecide = !store.liveIDs(inMonth: key(month)).isEmpty
        return Button { router.push(.final(month: key(month))) } label: {
            VStack(spacing: 5) {
                Color.clear.aspectRatio(1, contentMode: .fit)
                    .overlay {
                        if let winner {
                            AssetImage(id: winner, side: 130)
                        } else if canDecide {
                            VStack(spacing: 4) {
                                Image(systemName: "crown").font(.title3)
                                Text(L("calendar_decide")).font(.footnote.weight(.semibold))
                            }
                            .foregroundStyle(Color.brand)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color.brandSoft)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay {
                        if winner == nil, !canDecide {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        }
                    }
                Text(Self.monthName(month)).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .disabled(!canDecide)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.monthName(month))
        .accessibilityValue(winner != nil ? L("calendar_a11y_decided") : canDecide ? L("calendar_decide") : L("calendar_a11y_empty"))
        .accessibilityAddTraits(.isButton)
    }
}
