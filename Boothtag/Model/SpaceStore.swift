import Foundation
import Observation

/// Names, colors and icons per Space, saved as JSON in Application Support.
@MainActor
@Observable
final class SpaceStore {
    private(set) var infos: [String: SpaceInfo] = [:]
    @ObservationIgnored let fileURL: URL

    static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Boothtag", isDirectory: true).appendingPathComponent("spaces.json")
    }

    init(fileURL: URL = SpaceStore.defaultURL) {
        self.fileURL = fileURL
        load()
    }

    func info(for key: String) -> SpaceInfo? { infos[key] }

    func update(_ space: SpaceEntry, _ mutate: (inout SpaceInfo) -> Void) {
        var info = infos[space.key] ?? SpaceInfo(lastDisplayID: space.displayID, lastIndex: space.indexOnDisplay)
        mutate(&info)
        infos[space.key] = info
        save()
    }

    func reconcile(with spaces: [SpaceEntry]) {
        let updated = Self.reconciled(infos, with: spaces)
        guard updated != infos else { return }
        infos = updated
        save()
    }

    /// Updates where each known Space was last seen. When a Space that used to be keyed
    /// by position gains a real uuid, its settings move to the uuid key. Settings for
    /// Spaces that are gone are kept, in case they come back (e.g. a display returns).
    nonisolated static func reconciled(_ infos: [String: SpaceInfo], with spaces: [SpaceEntry]) -> [String: SpaceInfo] {
        var result = infos
        let liveKeys = Set(spaces.map(\.key))
        for space in spaces {
            if result[space.key] == nil {
                let positional = SpaceEntry.positionalKey(displayID: space.displayID, index: space.indexOnDisplay)
                if positional != space.key, !liveKeys.contains(positional), let old = result[positional] {
                    result[space.key] = old
                    result[positional] = nil
                }
            }
            if var info = result[space.key],
               info.lastDisplayID != space.displayID || info.lastIndex != space.indexOnDisplay {
                info.lastDisplayID = space.displayID
                info.lastIndex = space.indexOnDisplay
                result[space.key] = info
            }
        }
        return result
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        infos = (try? JSONDecoder().decode([String: SpaceInfo].self, from: data)) ?? [:]
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(infos).write(to: fileURL, options: .atomic)
        } catch {
            NSLog("Boothtag: failed to save spaces: \(error)")
        }
    }
}
