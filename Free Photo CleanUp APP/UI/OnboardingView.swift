//
//  OnboardingView.swift
//  Free Photo CleanUp APP
//

import SwiftUI
import Photos

struct OnboardingView: View {
    @EnvironmentObject private var access: PhotoAccess

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 20) {
                    illustration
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

    private var illustration: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.brandSoft)
                .frame(width: 130, height: 150)
                .overlay(Image(systemName: "photo").font(.system(size: 44)).foregroundStyle(Color.brand.opacity(0.6)))
                .rotationEffect(.degrees(-8))
                .offset(x: -34, y: 6)
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.surface)
                .frame(width: 130, height: 150)
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.hairline, lineWidth: 1)
                )
                .overlay(Image(systemName: "lock.shield.fill").font(.system(size: 48)).foregroundStyle(Color.brand))
                .rotationEffect(.degrees(7))
                .offset(x: 30, y: -4)
        }
        .frame(height: 180)
        .accessibilityHidden(true)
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
