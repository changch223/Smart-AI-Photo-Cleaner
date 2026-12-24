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

    @State private var reminderOn = ReminderScheduler.isEnabled
    @State private var reminderDenied = false
    @State private var showRescan = false

    var body: some View {
        List {
            adsSection
            reminderSection
            accessSection
            statsSection
            scanSection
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
                set: { on in
                    reminderOn = on
                    Task {
                        let applied = await ReminderScheduler.setEnabled(on)
                        reminderOn = applied
                        reminderDenied = on && !applied
                    }
                }))
        } header: {
            Text(L("settings_reminder_section"))
        } footer: {
            if reminderDenied {
                Text(L("settings_reminder_denied"))
            }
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

    private var aboutSection: some View {
        Section(L("settings_about")) {
            NavigationLink(value: Route.privacy) { Text(L("settings_privacy")) }
            if let url = URL(string: "https://changch223.github.io/Smart-AI-Photo-Cleaner/privacy.html") {
                Link(L("settings_privacy_policy"), destination: url)
            }
            if let url = URL(string: "https://changch223.github.io/Smart-AI-Photo-Cleaner/") {
                Link(L("settings_contact"), destination: url)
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
