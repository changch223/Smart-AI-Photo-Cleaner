//
//  Collection+Safe.swift
//  Free Photo CleanUp APP
//

import Foundation

extension Collection {
    subscript(safe index: Index) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
