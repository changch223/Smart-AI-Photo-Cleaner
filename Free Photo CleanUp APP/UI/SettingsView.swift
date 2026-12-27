//
//  SettingsView.swift
//  Free Photo CleanUp APP
//

import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var engine: ScanEngine
    @EnvironmentObject private var access: PhotoAccess
    @EnvironmentObject private var purchase: PurchaseManager
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var game: GameStore

    @State private var reminderOn = ReminderScheduler.isEnabled
    @State private var reminderDenied = false
    @State private var plan = ReminderScheduler.plan
    @State private var reminderTask: Task<Void, Never>?
    @State private var widgetPhoto = WidgetSync.showsPhoto
    @State private var usageOn = UsageReporter.shared.isOn
    @State private var showRescan = false

    var body: some View {
        List {
            adsSection
            gameSection
            reminderSection
            if UsageReporter.shared.isAvailable { usageSection }
            accessSection
            statsSection
            scanSection
            voiceSection
            aboutSection
            #if DEBUG
            debugSection
            #endif
        }
        .scrollContentBackground(.hidden)
        .background(Color.appBackground)
        .navigationTitle(L("settings_title"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // 起動時に商品を読めなかった場合（圏外など）は、ここで読み直す
            if purchase.product == nil, !purchase.isAdFree { await purchase.loadProduct() }
        }
        .task {
            // 表示するトグルは実際の通知許可状態に合わせる
            let state = await ReminderScheduler.effectiveState()
            reminderOn = state.isOn
            reminderDenied = state.storedOnButUnauthorized
        }
        .confirmationDialog(L("settings_rescan_title"), isPresented: $showRescan, titleVisibility: .visible) {
            Button(L("settings_rescan_action")) {
                engine.rescanAll()
                router.popToRoot()
            }
            Button(L("cancel"), role: .cancel) {}
        } message: {
            Text(L("settings_rescan_message"))
        }
    }

    // MARK: Sections

    private var adsSection: some View {
        Section(L("settings_ads")) {
            if purchase.isAdFree {
                Label(L("settings_ad_free_active"), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Color.brand)
            } else {
                if let product = purchase.product {
                    Button(L("settings_remove_ads", product.displayPrice)) {
                        Task { _ = await purchase.purchase() }
                    }
                } else {
                    Button(L("settings_unavailable")) {}
                        .disabled(true)
                }
            }
            Button(L("settings_restore")) { Task { await purchase.restore() } }
            if purchase.isWorking {
                HStack { Spacer(); ProgressView(); Spacer() }
            }
        }
    }

    private var reminderSection: some View {
        Section {
            Toggle(L("settings_reminder"), isOn: Binding(
                get: { reminderOn },
                set: { reminderOn = $0; applyReminder(after: 0) }))
            if reminderOn {
                HStack(spacing: 4) {
                    ForEach(weekdays, id: \.self) { day in
                        let on = plan.days.contains(day)
                        Button {
                            Haptics.selection()
                            if on { plan.days.remove(day) } else { plan.days.insert(day) }
                            applyReminder(after: 0.6)
                        } label: {
                            Text(Calendar.current.veryShortStandaloneWeekdaySymbols[day - 1])
                                .font(.headline)
                                .foregroundStyle(on ? Color.onBrand : Color.primary)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(on ? Color.brand : Color.surfaceAlt, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Calendar.current.standaloneWeekdaySymbols[day - 1])
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                DatePicker(L("settings_reminder_time"), selection: Binding(
                    get: { Calendar.current.date(bySettingHour: plan.hour, minute: plan.minute, second: 0, of: Date()) ?? Date() },
                    set: { date in
                        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                        plan.hour = c.hour ?? plan.hour
                        plan.minute = c.minute ?? plan.minute
                        applyReminder(after: 0.6)
                    }), displayedComponents: .hourAndMinute)
            }
        } header: {
            Text(L("settings_reminder_section"))
        } footer: {
            if reminderDenied {
                Text(L("settings_reminder_denied"))
            } else if reminderOn {
                Text(plan.days.isEmpty ? L("settings_reminder_monthly") : L("settings_reminder_days"))
            }
        }
    }

    /// 地域の「週の始まり」に合わせた並び
    private var weekdays: [Int] { (0..<7).map { (Calendar.current.firstWeekday - 1 + $0) % 7 + 1 } }

    /// 続けて変更したときは、最後の内容だけを予約する
    private func applyReminder(after delay: Double) {
        reminderTask?.cancel()
        let on = reminderOn, plan = plan, previous = reminderTask
        reminderTask = Task {
            await previous?.value
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            let applied = await ReminderScheduler.apply(on: on, plan: plan)
            guard !Task.isCancelled else { return }
            reminderOn = applied
            reminderDenied = on && !applied
        }
    }

    private var gameSection: some View {
        Section {
            NavigationLink(value: Route.themes) { Text(L("themes_title")) }
            NavigationLink(value: Route.taste) { LabeledContent(L("learn_title"), value: game.data.taste.title) }
            Toggle(L("settings_widget_photo"), isOn: $widgetPhoto)
                .onChange(of: widgetPhoto) { _, on in WidgetSync.showsPhoto = on }
        } header: {
            Text(L("settings_game"))
        } footer: {
            Text(L("settings_widget_photo_note"))
        }
    }

    private var usageSection: some View {
        Section {
            Toggle(L("usage_toggle"), isOn: $usageOn)
                .onChange(of: usageOn) { _, on in UsageReporter.shared.isOn = on }
        } header: {
            Text(L("usage_section"))
        } footer: {
            Text(L("usage_note"))
        }
    }

    private var accessSection: some View {
        Section(L("settings_access")) {
            LabeledContent(L("settings_access_status"),
                           value: access.isLimited ? L("settings_access_limited") : L("settings_access_full"))
            Button(L("open_settings")) { access.openSettings() }
            if access.isLimited {
                Button(L("home_limited_change")) { access.presentLimitedPicker() }
            }
        }
    }

    private var statsSection: some View {
        Section(L("settings_stats")) {
            LabeledContent(L("settings_stats_freed"), value: ByteFormat.string(CleanupStats.totalFreedBytes))
            LabeledContent(L("settings_stats_deleted"), value: L("settings_stats_deleted_value", CleanupStats.totalDeletedCount))
        }
    }

    private var scanSection: some View {
        Section(L("settings_scan")) {
            Button(L("settings_rescan")) { showRescan = true }
        }
    }

    #if DEBUG
    private var debugSection: some View {
        Section("Debug") {
            NavigationLink(value: Route.diagnostics) { Text(verbatim: "診断") }
        }
    }
    #endif

    private var voiceSection: some View {
        Section(L("settings_voice")) {
            Link(L("settings_review"), destination: AppLink.review)
            Link(L("settings_help"), destination: AppLink.support)
        }
    }

    private var aboutSection: some View {
        Section(L("settings_about")) {
            NavigationLink(value: Route.privacy) { Text(L("settings_privacy")) }
            if let url = URL(string: "https://changch223.github.io/Smart-AI-Photo-Cleaner/privacy.html") {
                Link(L("settings_privacy_policy"), destination: url)
            }
            LabeledContent(L("settings_version"), value: versionString)
        }
    }

    private var versionString: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "-"
        let b = info?["CFBundleVersion"] as? String ?? "-"
        return "\(v) (\(b))"
    }
}

struct PrivacyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                section("privacy_device_title", "privacy_device_body")
                section("privacy_upload_title", "privacy_upload_body")
                section("privacy_deleted_title", "privacy_deleted_body")
                section("privacy_ads_title", "privacy_ads_body")
                if UsageReporter.shared.isAvailable { section("usage_section", "usage_note") }
            }
            .padding(16)
        }
        .background(Color.appBackground)
        .navigationTitle(L("settings_privacy"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func section(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L(title)).font(.headline)
            Text(L(body))
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(padding: 16)
    }
}
