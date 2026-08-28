import AudioMixerCore
import XCTest

final class ProcessGroupingTests: XCTestCase {
    func testHelperProcessesShareOneBundleProfile() {
        let processes = [
            AudioProcessDescriptor(
                processObjectID: 10,
                pid: 100,
                bundleID: "com.google.Chrome",
                displayName: "Google Chrome",
                isRunningOutput: true
            ),
            AudioProcessDescriptor(
                processObjectID: 11,
                pid: 101,
                bundleID: "com.google.Chrome",
                displayName: "Google Chrome Helper",
                isRunningOutput: true
            )
        ]

        let apps = ProcessGrouping.group(processes)

        XCTAssertEqual(apps.count, 1)
        XCTAssertEqual(apps[0].bundleID, "com.google.Chrome")
        XCTAssertEqual(apps[0].processes.count, 2)
    }

    func testHelperBundleIDsNormalizeToParentApplication() {
        let processes = [
            AudioProcessDescriptor(
                processObjectID: 10,
                pid: 100,
                bundleID: "net.whatsapp.WhatsApp",
                displayName: "WhatsApp",
                isRunningOutput: true
            ),
            AudioProcessDescriptor(
                processObjectID: 11,
                pid: 101,
                bundleID: "net.whatsapp.WhatsApp.helper",
                displayName: "WhatsApp Helper",
                isRunningOutput: true
            )
        ]

        let apps = ProcessGrouping.group(processes)

        XCTAssertEqual(apps.map(\.bundleID), ["net.whatsapp.WhatsApp"])
        XCTAssertEqual(apps[0].processes.count, 2)
    }

    func testChromeInstancesWithDifferentInstanceIDsRemainSeparate() {
        let processes = [
            AudioProcessDescriptor(
                processObjectID: 10,
                pid: 100,
                bundleID: "com.google.Chrome.helper",
                displayName: "Google Chrome",
                isRunningOutput: true,
                applicationInstanceID: "chrome-data:/tmp/MacMixer-Chrome-Work",
                applicationInstanceLabel: "Chrome-Work"
            ),
            AudioProcessDescriptor(
                processObjectID: 11,
                pid: 101,
                bundleID: "com.google.Chrome.helper",
                displayName: "Google Chrome",
                isRunningOutput: true,
                applicationInstanceID: "chrome-data:/tmp/MacMixer-Chrome-Personal",
                applicationInstanceLabel: "Chrome-Personal"
            )
        ]

        let apps = ProcessGrouping.group(processes)

        XCTAssertEqual(apps.count, 2)
        XCTAssertEqual(
            Set(apps.map(\.id)),
            Set([
                "com.google.Chrome#instance:chrome-data:/tmp/MacMixer-Chrome-Work",
                "com.google.Chrome#instance:chrome-data:/tmp/MacMixer-Chrome-Personal"
            ])
        )
        XCTAssertEqual(
            Set(apps.map(\.displayName)),
            Set(["Google Chrome · Chrome-Work", "Google Chrome · Chrome-Personal"])
        )
    }

    func testChromeHelpersWithSameInstanceStayTogether() {
        let processes = [
            AudioProcessDescriptor(
                processObjectID: 10,
                pid: 100,
                bundleID: "com.google.Chrome.helper",
                displayName: "Google Chrome",
                isRunningOutput: true,
                applicationInstanceID: "chrome-data:/tmp/MacMixer-Chrome-Work",
                applicationInstanceLabel: "Chrome-Work"
            ),
            AudioProcessDescriptor(
                processObjectID: 11,
                pid: 101,
                bundleID: "com.google.Chrome.helper",
                displayName: "Google Chrome",
                isRunningOutput: true,
                applicationInstanceID: "chrome-data:/tmp/MacMixer-Chrome-Work",
                applicationInstanceLabel: "Chrome-Work"
            )
        ]

        let apps = ProcessGrouping.group(processes)

        XCTAssertEqual(apps.count, 1)
        XCTAssertEqual(apps[0].id, "com.google.Chrome#instance:chrome-data:/tmp/MacMixer-Chrome-Work")
        XCTAssertEqual(apps[0].processes.count, 2)
    }

    func testExcludedPIDsAreNotGrouped() {
        let process = AudioProcessDescriptor(
            processObjectID: 10,
            pid: 100,
            bundleID: "com.example.App",
            displayName: "Example",
            isRunningOutput: true
        )

        XCTAssertTrue(ProcessGrouping.group([process], excludedPIDs: [100]).isEmpty)
    }

    func testExcludedBundleIDsAreNotGroupedIncludingHelpers() {
        let processes = [
            AudioProcessDescriptor(
                processObjectID: 10,
                pid: 100,
                bundleID: MacMixerIdentity.bundleID,
                displayName: "MacMixer",
                isRunningOutput: true
            ),
            AudioProcessDescriptor(
                processObjectID: 11,
                pid: 101,
                bundleID: "\(MacMixerIdentity.bundleID).helper",
                displayName: "MacMixer Helper",
                isRunningOutput: true
            )
        ]

        XCTAssertTrue(
            ProcessGrouping.group(
                processes,
                excludedBundleIDs: [MacMixerIdentity.bundleID]
            ).isEmpty
        )
    }

    func testNonOutputProcessesAreIgnored() {
        let process = AudioProcessDescriptor(
            processObjectID: 10,
            pid: 100,
            bundleID: "com.example.App",
            displayName: "Example",
            isRunningOutput: false
        )

        XCTAssertTrue(ProcessGrouping.group([process]).isEmpty)
    }

    func testInputActiveVoiceProcessIsGroupedForCallVisibility() {
        let process = AudioProcessDescriptor(
            processObjectID: 10,
            pid: 100,
            bundleID: "net.whatsapp.WhatsApp",
            displayName: "WhatsApp",
            isRunningOutput: false,
            isRunningInput: true
        )

        let apps = ProcessGrouping.group([process])

        XCTAssertEqual(apps.map(\.displayName), ["WhatsApp"])
        XCTAssertFalse(apps[0].isRunningOutput)
        XCTAssertTrue(apps[0].isRunningInput)
    }

    func testUnresolvedPIDNamesAreNotShownAsAudioApps() {
        let processes = [
            AudioProcessDescriptor(
                processObjectID: 10,
                pid: 22107,
                bundleID: "com.apple.audio.coreaudiod",
                displayName: "Process 22107",
                isRunningOutput: true
            ),
            AudioProcessDescriptor(
                processObjectID: 11,
                pid: 782,
                bundleID: "com.apple.audio.coreaudiod.helper",
                displayName: "Process 782",
                isRunningOutput: true
            )
        ]

        XCTAssertTrue(ProcessGrouping.group(processes).isEmpty)
    }
}
