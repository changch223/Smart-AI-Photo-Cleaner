//
//  OnboardingView.swift
//  Free Photo CleanUp APP
//

import SwiftUI
import Photos

struct OnboardingView: View {
    @EnvironmentObject private var access: PhotoAccess
    @State private var picked: Bool?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 20) {
                    sample
                        .padding(.top, 24)
                    Text(L("onb_title"))
                        .font(.title2.weight(.bold))
                        .multilineTextAlignment(.center)
                    Text(L("onb_body"))
                        .font(.subheadline)
                        .foregroundStyle(Color.secondary)
                        .multilineTextAlignment(.center)
                    VStack(alignment: .leading, spacing: 14) {
                        point("magnifyingglass", L("onb_point_1"))
                        point("hand.raised", L("onb_point_2"))
                        point("clock.arrow.circlepath", L("onb_point_3"))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardSurface(padding: 16)
                }
                .padding(.horizontal, 20)
            }
            Button(L("onb_allow")) {
                Analytics.log("permission_prompt_shown")
                Task {
                    await access.request()
                    Analytics.log("permission_result", ["status": access.status.rawValue])
                }
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(20)
        }
        .background(Color.appBackground)
    }

    /// 見本で 1 回だけ遊べる。選ばなくても先へ進める
    private var sample: some View {
        VStack(spacing: 12) {
            Text(L("pack_question"))
                .font(.system(.title, design: .rounded).weight(.bold))
            HStack(spacing: 12) {
                sampleCard(awake: false)
                sampleCard(awake: true)
            }
            .frame(height: 170)
            Text(picked == nil ? L("onb_sample_hint") : L("onb_sample_done"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.brand)
                .multilineTextAlignment(.center)
        }
    }

    private func sampleCard(awake: Bool) -> some View {
        let chosen = picked == awake
        return Button {
            Haptics.success()
            withAnimation(.bouncy(duration: 0.35)) { picked = awake }
        } label: {
            CatIllustration(awake: awake)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay {
                    if chosen {
                        RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.brand, lineWidth: 5)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if chosen { CornerBadge(systemName: "checkmark", color: .brand, size: 30).padding(8) }
                }
                .opacity(picked == nil || chosen ? 1 : 0.5)
                .scaleEffect(chosen ? 1.03 : 1)
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(awake ? L("onb_sample_awake") : L("onb_sample_asleep"))
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func point(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.brand)
                .frame(width: 28)
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct AccessDeniedView: View {
    @EnvironmentObject private var access: PhotoAccess

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 56))
                .foregroundStyle(Color.caution)
                .accessibilityHidden(true)
            Text(L("denied_title"))
                .font(.title2.weight(.bold))
                .multilineTextAlignment(.center)
            Text(L("denied_body"))
                .font(.subheadline)
                .foregroundStyle(Color.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            Button(L("open_settings")) { access.openSettings() }
                .buttonStyle(PrimaryButtonStyle())
        }
        .padding(20)
        .background(Color.appBackground)
    }
}
