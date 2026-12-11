import Foundation
import Testing
@testable import Boothtag

private func space(_ uuid: String, display: String = "A", index: Int) -> SpaceEntry {
    SpaceEntry(id: UInt64(index), uuid: uuid, displayID: display, indexOnDisplay: index, desktopNumber: index, isFullscreen: false, ownerPID: nil)
}

struct SpaceStoreTests {
    @Test func positionalKeyMigratesToUUID() {
        let infos = ["A#1": SpaceInfo(name: "Mail", lastDisplayID: "A", lastIndex: 1)]
        let result = SpaceStore.reconciled(infos, with: [space("u1", index: 1)])
        #expect(result["u1"]?.name == "Mail")
        #expect(result["A#1"] == nil)
    }

    @Test func positionalKeyStaysWhileStillPositional() {
        let infos = ["A#1": SpaceInfo(name: "Mail", lastDisplayID: "A", lastIndex: 1)]
        let result = SpaceStore.reconciled(infos, with: [space("", index: 1)])
        #expect(result == infos)
    }

    @Test func doesNotStealExistingInfo() {
        let infos = [
            "A#1": SpaceInfo(name: "Old", lastDisplayID: "A", lastIndex: 1),
            "u1": SpaceInfo(name: "Current", lastDisplayID: "A", lastIndex: 1),
        ]
        let result = SpaceStore.reconciled(infos, with: [space("u1", index: 1)])
        #expect(result["u1"]?.name == "Current")
    }

    @Test func tracksMovedSpacesAndKeepsMissingOnes() {
        let infos = [
            "u1": SpaceInfo(name: "Code", lastDisplayID: "A", lastIndex: 1),
            "gone": SpaceInfo(name: "Gone", lastDisplayID: "B", lastIndex: 1),
        ]
        let result = SpaceStore.reconciled(infos, with: [space("u1", display: "B", index: 3)])
        #expect(result["u1"]?.lastDisplayID == "B")
        #expect(result["u1"]?.lastIndex == 3)
        #expect(result["gone"]?.name == "Gone")
    }

    @MainActor
    @Test func savesAndLoadsJSON() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("spaces.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let store = SpaceStore(fileURL: url)
        store.update(space("u1", index: 1)) {
            $0.name = "寫作"
            $0.colorIndex = 3
            $0.icon = .emoji("✍️")
        }
        let reloaded = SpaceStore(fileURL: url)
        #expect(reloaded.info(for: "u1")?.name == "寫作")
        #expect(reloaded.info(for: "u1")?.colorIndex == 3)
        #expect(reloaded.info(for: "u1")?.icon == .emoji("✍️"))
    }
}
