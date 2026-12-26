//
//  WidgetViews.swift
//  ウィジェットの見た目。アプリ本体の確認画面（DEBUG）でも同じものを使う
//

import SwiftUI
import UIKit

func WL(_ key: String, _ args: CVarArg...) -> String {
    let format = NSLocalizedString(key, tableName: "Widget", comment: "")
    return args.isEmpty ? format : String(format: format, locale: Locale.current, arguments: args)
}

enum WidgetColor {
    static let brand = Color(red: 8 / 255, green: 127 / 255, blue: 112 / 255)
}

struct PackWidgetContent: View {
    enum Size { case small, medium, circle, rectangle }
    let size: Size
    let snapshot: WidgetSnapshot
    let date: Date

    private var played: Bool { snapshot.hasPlayed(on: date) }
    private var days: Int { snapshot.daysPlayed(inMonthOf: date) }

    var body: some View {
        switch size {
        case .small:
            VStack(alignment: .leading, spacing: 8) {
                cat(true)
                text
            }
            .foregroundStyle(Color.white)
        case .medium:
            HStack(spacing: 14) {
                HStack(spacing: 8) { cat(false); cat(true) }.frame(maxWidth: 170)
                text
            }
            .foregroundStyle(Color.white)
        case .circle:
            VStack(spacing: 0) {
                Image(systemName: played ? "checkmark" : "photo.on.rectangle.angled").font(.headline)
                Text(verbatim: "\(days)").font(.system(.title3, design: .rounded).weight(.bold)).monospacedDigit()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(WL("widget_days", days))
        case .rectangle:
            VStack(alignment: .leading, spacing: 1) {
                Text(WL("widget_pack")).font(.headline)
                Text(played ? WL("widget_played") : WL("widget_ready"))
                Text(WL("widget_days", days))
            }
            .font(.footnote)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func cat(_ awake: Bool) -> some View {
        CatIllustration(awake: awake).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(played ? WL("widget_again") : WL("widget_question"))
                .font(.system(.headline, design: .rounded).weight(.bold))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            Text(WL("widget_days", days)).font(.footnote).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PhotoWidgetContent: View {
    let snapshot: WidgetSnapshot
    let photo: UIImage?

    var body: some View {
        if let photo {
            Color.clear
                .overlay { Image(uiImage: photo).resizable().scaledToFill().accessibilityHidden(true) }
                .overlay(alignment: .bottomLeading) {
                    Text(caption)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.55), in: Capsule())
                        .padding(10)
                }
                .clipped()
        } else {
            VStack(alignment: .leading, spacing: 8) {
                CatIllustration().clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(WL("widget_album")).font(.system(.headline, design: .rounded).weight(.bold))
                    Text(WL("widget_album_count", snapshot.albumCount)).font(.footnote)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(Color.white)
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(WidgetColor.brand)
        }
    }

    private var caption: String {
        snapshot.photoMonth.map { WL("widget_month_photo", DayKey.monthTitle($0)) } ?? WL("widget_album")
    }
}
