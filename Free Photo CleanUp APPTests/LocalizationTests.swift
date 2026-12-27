//
//  LocalizationTests.swift
//  すべての言語に、同じキーと同じ書式の文があるか
//

import Foundation
import Testing
@testable import Free_Photo_CleanUp_APP

struct LocalizationTests {
    private static let languages = ["ja", "zh-Hans", "zh-Hant", "zh-HK", "es", "pt-BR", "ko", "de", "fr"]

    private func table(_ name: String, _ language: String) throws -> [String: String] {
        let url = try #require(Bundle.main.url(forResource: name, withExtension: "strings", subdirectory: nil, localization: language))
        return try #require(NSDictionary(contentsOf: url) as? [String: String])
    }

    /// 引数の番号と型。順番を入れ替えた訳でも比べられる
    private func arguments(_ text: String) -> [Int: String] {
        var next = 0
        var out: [Int: String] = [:]
        for m in text.replacingOccurrences(of: "%%", with: "").matches(of: /%(?:(\d+)\$)?([d@])/) {
            next += 1
            out[m.1.flatMap { Int($0) } ?? next] = String(m.2)
        }
        return out
    }

    @Test(arguments: languages, ["Localizable", "Widget"])
    func matchesEnglish(language: String, name: String) throws {
        let english = try table(name, "en")
        let other = try table(name, language)
        #expect(Set(other.keys) == Set(english.keys))
        for (key, text) in english {
            let translated = other[key] ?? ""
            #expect(!translated.isEmpty, "\(language) \(key)")
            #expect(arguments(translated) == arguments(text), "\(language) \(key)")
        }
    }
}
