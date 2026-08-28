import Foundation

public enum ProcessGrouping {
    private struct GroupKey: Hashable {
        let bundleID: String
        let instanceID: String?
    }

    private static func profileID(for bundleID: String) -> String {
        let lowercased = bundleID.lowercased()
        guard let helperRange = lowercased.range(of: ".helper") else {
            return bundleID
        }
        return String(bundleID[..<helperRange.lowerBound])
    }

    public static func group(
        _ processes: [AudioProcessDescriptor],
        excludedPIDs: Set<Int32> = [],
        excludedBundleIDs: Set<String> = []
    ) -> [MixerApp] {
        let normalizedExcludedBundleIDs = Set(
            excludedBundleIDs.map { profileID(for: $0).lowercased() }
        )
        let eligible = processes
            .filter { $0.isRunningOutput || $0.isRunningInput }
            .filter { !excludedPIDs.contains($0.pid) }
            .filter { process in
                guard let bundleID = process.bundleID else { return true }
                return !normalizedExcludedBundleIDs.contains(profileID(for: bundleID).lowercased())
            }
            .filter { process in
                let name = process.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
                return !name.isEmpty && !name.hasPrefix("Process ")
            }

        let grouped = Dictionary(grouping: eligible) { process in
            GroupKey(
                bundleID: process.bundleID.map(profileID(for:)) ?? "pid:\(process.pid)",
                instanceID: process.applicationInstanceID
            )
        }

        return grouped.compactMap { key, values in
            let bundleID = key.bundleID
            let name = values
                .map(\.displayName)
                .sorted { lhs, rhs in
                    let lhsHelper = lhs.localizedCaseInsensitiveContains("helper")
                    let rhsHelper = rhs.localizedCaseInsensitiveContains("helper")
                    if lhsHelper != rhsHelper { return !lhsHelper }
                    return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
                }
                .first(where: { !$0.isEmpty }) ?? bundleID
            return MixerApp(
                bundleID: bundleID,
                displayName: name,
                processes: values.sorted { $0.processObjectID < $1.processObjectID },
                instanceID: key.instanceID,
                instanceLabel: values.compactMap(\.applicationInstanceLabel).first
            )
        }
        .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }
}
