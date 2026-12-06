import Foundation
import XCTest

extension XCTestCase {
    /// Preferences of their own for one test, removed with their file when the test ends.
    func makeTestDefaults() throws -> UserDefaults {
        let suiteName = "PomodoroCoreTests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock { UserDefaults.removeTestSuite(named: suiteName) }
        return defaults
    }
}

extension UserDefaults {
    /// `removePersistentDomain` empties a suite but leaves its file in ~/Library/Preferences,
    /// one per suite name ever used; delete the file too.
    static func removeTestSuite(named suiteName: String) {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        CFPreferencesAppSynchronize(suiteName as CFString)
        let file = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Preferences/\(suiteName).plist")
        try? FileManager.default.removeItem(at: file)
    }
}
