import AudioMixerCore
import XCTest

final class ProfileStoreTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        let suiteName = "MacMixerTests.\(UUID().uuidString)"
        return UserDefaults(suiteName: suiteName)!
    }

    func testProfilesRoundTripByBundleID() throws {
        let defaults = makeDefaults()
        let store = ProfileStore(defaults: defaults)
        let profile = AppProfile(bundleID: "com.google.Chrome", volume: 0.25, muted: true)

        try store.update(profile)

        XCTAssertEqual(store.load()[profile.bundleID], profile)
    }

    func testMalformedDocumentFallsBackToEmptyProfiles() {
        let defaults = makeDefaults()
        defaults.set(Data("not-json".utf8), forKey: "MacMixer.profileDocument")
        let store = ProfileStore(defaults: defaults)

        XCTAssertTrue(store.load().isEmpty)
    }

    func testDuplicateProfileEntriesUseTheLastValue() throws {
        let defaults = makeDefaults()
        let store = ProfileStore(defaults: defaults)
        let document = ProfileDocument(profiles: [
            AppProfile(bundleID: "com.google.Chrome", volume: 0.25),
            AppProfile(bundleID: "com.google.Chrome", volume: 0.75, muted: true)
        ])
        defaults.set(try JSONEncoder().encode(document), forKey: "MacMixer.profileDocument")

        XCTAssertEqual(
            store.load()["com.google.Chrome"],
            AppProfile(bundleID: "com.google.Chrome", volume: 0.75, muted: true)
        )
    }

    func testSaveDeduplicatesValuesWithTheSameEmbeddedBundleID() throws {
        let defaults = makeDefaults()
        let store = ProfileStore(defaults: defaults)
        let profiles = [
            "com.google.Chrome": AppProfile(bundleID: "com.google.Chrome", volume: 0.25),
            "compound": AppProfile(bundleID: "com.google.Chrome", volume: 0.75)
        ]

        try store.save(profiles)

        XCTAssertEqual(
            store.load()["com.google.Chrome"],
            AppProfile(bundleID: "com.google.Chrome", volume: 0.75)
        )
    }

    func testResetRemovesAllProfiles() throws {
        let defaults = makeDefaults()
        let store = ProfileStore(defaults: defaults)
        try store.update(AppProfile(bundleID: "com.example.App", volume: 0.4))

        store.removeAll()

        XCTAssertTrue(store.load().isEmpty)
    }
}
