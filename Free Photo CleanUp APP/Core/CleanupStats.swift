//
//  CleanupStats.swift
//  Free Photo CleanUp APP
//

import Foundation

enum CleanupStats {
    private static let freedKey = "CleanupStats.totalFreedBytes"
    private static let countKey = "CleanupStats.totalDeletedCount"
    private static let launchKey = "CleanupStats.launchCount"

    static var totalFreedBytes: Int64 {
        get { Int64(UserDefaults.standard.object(forKey: freedKey) as? Int ?? 0) }
        set { UserDefaults.standard.set(Int(newValue), forKey: freedKey) }
    }

    static var totalDeletedCount: Int {
        get { UserDefaults.standard.integer(forKey: countKey) }
        set { UserDefaults.standard.set(newValue, forKey: countKey) }
    }

    static var launchCount: Int {
        get { UserDefaults.standard.integer(forKey: launchKey) }
        set { UserDefaults.standard.set(newValue, forKey: launchKey) }
    }

    static func record(count: Int, bytes: Int64) {
        totalDeletedCount += max(0, count)
        totalFreedBytes += max(0, bytes)
    }

    static func registerLaunch() {
        launchCount += 1
    }
}
