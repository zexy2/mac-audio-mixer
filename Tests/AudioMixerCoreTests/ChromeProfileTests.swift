import AudioMixerCore
import Foundation
import XCTest

final class ChromeProfileTests: XCTestCase {
    func testChromeProfilePathsUseCurrentUsersHomeDirectory() {
        let home = FileManager.default.homeDirectoryForCurrentUser.path

        XCTAssertTrue(ChromeProfilePaths.userDataDirectory.path.hasPrefix(home))
        XCTAssertTrue(ChromeProfilePaths.instancesDirectory.path.hasPrefix(home))
    }

    func testActiveProfilesUseLastActiveOrderAndProfileNames() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let localState = directory.appendingPathComponent("Local State")
        let document: [String: Any] = [
            "profile": [
                "last_active_profiles": ["Profile 2", "Default"],
                "info_cache": [
                    "Default": ["name": "Primary"],
                    "Profile 2": ["name": "Work"]
                ]
            ]
        ]
        try JSONSerialization.data(withJSONObject: document).write(to: localState)

        XCTAssertEqual(
            try ChromeProfileCatalog.activeProfiles(from: localState),
            [
                ChromeProfile(directoryName: "Profile 2", displayName: "Work"),
                ChromeProfile(directoryName: "Default", displayName: "Primary")
            ]
        )
    }

    func testInstancePlanUsesDistinctSafeDestinations() {
        let root = URL(fileURLWithPath: "/tmp/MacMixer Chrome Instances")
        let source = URL(fileURLWithPath: "/tmp/MacMixer-Chrome-Source")
        let first = ChromeInstancePlan(
            profile: ChromeProfile(directoryName: "Profile 2", displayName: "Work Profile"),
            sourceUserDataDirectory: source,
            destinationRoot: root
        )
        let second = ChromeInstancePlan(
            profile: ChromeProfile(directoryName: "Default", displayName: "Primary"),
            sourceUserDataDirectory: source,
            destinationRoot: root
        )

        XCTAssertNotEqual(first.destinationUserDataDirectory, second.destinationUserDataDirectory)
        XCTAssertEqual(first.launchArguments.last, "--profile-directory=Default")
        XCTAssertFalse(first.destinationUserDataDirectory.path.contains("/" + "Profile 2" + "/"))
    }

    func testCloneCopiesSelectedProfileAndIsolatesLocalState() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("Chrome")
        let sourceProfile = source.appendingPathComponent("Profile 2")
        try FileManager.default.createDirectory(at: sourceProfile, withIntermediateDirectories: true)
        try Data("bookmarks".utf8).write(to: sourceProfile.appendingPathComponent("Bookmarks"))

        let localState: [String: Any] = [
            "profile": [
                "last_active_profiles": ["Profile 2"],
                "profiles_order": ["Profile 2", "Default"],
                "last_used": "Profile 2",
                "info_cache": [
                    "Profile 2": ["name": "Work"],
                    "Default": ["name": "Primary"]
                ]
            ],
            "os_crypt": ["encrypted_key": "preserved"]
        ]
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: localState)
            .write(to: source.appendingPathComponent("Local State"))

        let plan = ChromeInstancePlan(
            profile: ChromeProfile(directoryName: "Profile 2", displayName: "Work"),
            sourceUserDataDirectory: source,
            destinationRoot: directory.appendingPathComponent("Instances")
        )
        try ChromeProfileCloner().clone(plan)

        XCTAssertTrue(
            FileManager.default.fileExists(
                atPath: plan.destinationUserDataDirectory
                    .appendingPathComponent("Default/Bookmarks").path
            )
        )
        let copiedData = try Data(contentsOf: plan.destinationUserDataDirectory.appendingPathComponent("Local State"))
        let copied = try XCTUnwrap(JSONSerialization.jsonObject(with: copiedData) as? [String: Any])
        let copiedProfile = try XCTUnwrap(copied["profile"] as? [String: Any])
        XCTAssertEqual(copiedProfile["last_active_profiles"] as? [String], ["Default"])
        XCTAssertEqual((copiedProfile["info_cache"] as? [String: Any])?.keys.sorted(), ["Default"])
        XCTAssertEqual((copied["os_crypt"] as? [String: Any])?["encrypted_key"] as? String, "preserved")
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacMixerChromeTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}
