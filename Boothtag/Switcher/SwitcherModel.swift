import Foundation
import Observation

struct SwitcherRow: Identifiable, Equatable {
    let id: String
    let space: SpaceEntry
    let name: String
    /// The digit that jumps here from an empty search field, if any.
    let digit: Int?
    let icon: SpaceIcon?
    let colorIndex: Int?
    let isActive: Bool
    let isPinnedPrevious: Bool
    /// Shown above the row when the list is grouped by display.
    let sectionTitle: String?
}

/// State of the Quick Switcher while it is open.
@MainActor
@Observable
final class SwitcherModel {
    var query = "" { didSet { selection = 0 } }
    var selection = 0
    /// Fixed each time the panel opens, so the panel does not jump around while filtering.
    var listHeight: CGFloat = 0

    /// Back to the state the panel opens in.
    func reset() {
        query = ""
        selection = 0
        listHeight = SwitcherView.listHeight(for: rows)
    }

    @ObservationIgnored let app: AppModel
    @ObservationIgnored var onJump: ((SpaceEntry) -> Void)?
    @ObservationIgnored var onEdit: ((SpaceEntry) -> Void)?
    @ObservationIgnored var onClose: (() -> Void)?

    static let pinPreviousKey = "pinPreviousSpace"

    init(app: AppModel) { self.app = app }

    var rows: [SwitcherRow] {
        let layout = app.layout
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty {
            let spaces = layout.allSpaces
            return FuzzyMatcher.rank(trimmed, spaces.map(app.displayName)).map { row(spaces[$0]) }
        }
        var result: [SwitcherRow] = []
        if UserDefaults.standard.bool(forKey: Self.pinPreviousKey), let previous = app.previousSpace {
            result.append(row(previous, pinned: true))
        }
        let grouped = layout.displays.count > 1
        for display in layout.displays {
            for (i, space) in display.spaces.enumerated() {
                let title = grouped && i == 0 ? app.displayName(ofDisplay: display.displayID) : nil
                result.append(row(space, section: title))
            }
        }
        return result
    }

    private func row(_ space: SpaceEntry, pinned: Bool = false, section: String? = nil) -> SwitcherRow {
        SwitcherRow(
            id: (pinned ? "previous:" : "") + space.key,
            space: space,
            name: app.displayName(space),
            digit: space.desktopNumber.flatMap { (1...9).contains($0) ? $0 : nil },
            icon: app.icon(space),
            colorIndex: app.colorIndex(space),
            isActive: space.id == app.layout.activeSpaceID,
            isPinnedPrevious: pinned,
            sectionTitle: section
        )
    }

    // MARK: Commands from the search field

    func moveSelection(_ delta: Int) {
        let count = rows.count
        guard count > 0 else { return }
        selection = (selection + delta + count) % count
    }

    func submit() {
        let rows = rows
        guard rows.indices.contains(selection) else { return }
        onJump?(rows[selection].space)
    }

    func edit() {
        let rows = rows
        guard rows.indices.contains(selection) else { return }
        onEdit?(rows[selection].space)
    }

    /// A digit typed into an empty search field jumps to that desktop number.
    /// Returns true when it was handled (and the digit should not be typed).
    func handleDigit(_ text: String) -> Bool {
        guard query.isEmpty, text.count == 1, let n = Int(text), (1...9).contains(n),
              let space = app.layout.space(desktopNumber: n) else { return false }
        onJump?(space)
        return true
    }
}
