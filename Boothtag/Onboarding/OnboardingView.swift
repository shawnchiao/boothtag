import AppKit
import KeyboardShortcuts
import SwiftUI

@MainActor
final class OnboardingWindowController {
    static let completedKey = "didCompleteOnboarding"
    private let app: AppModel
    private var window: NSWindow?

    init(app: AppModel) { self.app = app }

    func show() {
        let window = window ?? makeWindow()
        self.window = window
        Foreground.show(window)
    }

    private func makeWindow() -> NSWindow {
        let view = OnboardingView(app: app, openedAt: Date()) { [weak self] in
            UserDefaults.standard.set(true, forKey: Self.completedKey)
            self?.window?.close()
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = String(localized: "Set Up Boothtag")
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}

struct OnboardingView: View {
    let app: AppModel
    let openedAt: Date
    let done: () -> Void

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            OnboardingContent(
                status: SystemStatus.current(layout: app.layout),
                triedJumpBack: (app.lastJumpBackAt ?? .distantPast) > openedAt,
                done: done
            )
        }
    }
}

private struct OnboardingStep: Identifiable {
    let id: String
    let isDone: Bool
    let title: String
    let detail: String
    let action: String?
    let perform: () -> Void
}

struct OnboardingContent: View {
    let status: SystemStatus
    let triedJumpBack: Bool
    let done: () -> Void
    @State private var celebrated = false

    private var steps: [OnboardingStep] {
        let shown = min(status.desktopCount, SymbolicHotkeys.maxDesktopShortcut)
        return [
            OnboardingStep(
                id: "ax", isDone: status.canPostEvents,
                title: String(localized: "Allow Accessibility access"),
                detail: String(localized: "Boothtag switches Spaces by pressing Mission Control’s shortcuts for you. Turn it on in Privacy & Security › Accessibility."),
                action: String(localized: "Open Accessibility…")
            ) {
                _ = CGRequestPostEventAccess()
                SystemSettingsLink.open(SystemSettingsLink.accessibility)
            },
            OnboardingStep(
                id: "mru", isDone: status.autoRearrangeOff,
                title: String(localized: "Keep Spaces in a fixed order"),
                detail: String(localized: "In Desktop & Dock › Mission Control, turn off “Automatically rearrange Spaces based on most recent use”."),
                action: String(localized: "Open Desktop & Dock…")
            ) {
                SystemSettingsLink.open(SystemSettingsLink.desktopAndDock)
            },
            OnboardingStep(
                id: "keys", isDone: status.allDesktopShortcutsOn,
                title: String(localized: "Turn on “Switch to Desktop” shortcuts"),
                detail: String(localized: "\(status.desktopsWithShortcut) of \(shown) on. Turn them on in Keyboard › Keyboard Shortcuts › Mission Control to jump directly, on any display."),
                action: String(localized: "Open Keyboard Shortcuts…")
            ) {
                SystemSettingsLink.open(SystemSettingsLink.keyboardShortcuts)
            },
            OnboardingStep(
                id: "back", isDone: triedJumpBack,
                title: String(localized: "Try “jump back”"),
                detail: String(localized: "Switch to another Space, then press this shortcut to come back."),
                action: nil, perform: {}
            ),
        ]
    }

    var body: some View {
        let steps = steps
        let doneCount = steps.filter(\.isDone).count
        let allDone = doneCount == steps.count
        let firstPending = steps.first { !$0.isDone }?.id

        VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                Text("Set Up Boothtag").font(Theme.Font.title)
                HStack(spacing: Theme.Spacing.m) {
                    ProgressView(value: Double(doneCount), total: Double(steps.count))
                        .progressViewStyle(.linear)
                        .animation(Theme.Motion.reduceMotion ? nil : .easeOut(duration: 0.4), value: doneCount)
                    Text("\(doneCount)/\(steps.count)")
                        .font(Theme.Font.small)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                ForEach(steps) { step in
                    stepRow(step, isNext: step.id == firstPending)
                }
            }
            .animation(Theme.Motion.standard, value: doneCount)

            if allDone {
                HStack(spacing: Theme.Spacing.s) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(.green)
                        .scaleEffect(celebrated ? 1 : 0.4)
                        .opacity(celebrated ? 1 : 0)
                    Text("All set. Press \(switcherShortcut) any time to jump.")
                        .font(Theme.Font.body)
                }
                .transition(.opacity)
            }

            HStack {
                Spacer()
                if allDone {
                    Button("Done", action: done)
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("Later", action: done)
                        .buttonStyle(.borderless)
                }
            }
        }
        .padding(Theme.Spacing.xl + Theme.Spacing.s)
        .frame(width: 520)
        .onAppear { celebrated = allDone }
        .onChange(of: allDone) { _, now in
            guard now else { return }
            if Theme.Motion.reduceMotion {
                celebrated = true
            } else {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.55)) { celebrated = true }
            }
        }
    }

    private var switcherShortcut: String {
        KeyboardShortcuts.getShortcut(for: .toggleSwitcher)?.description ?? "⌃⌥Space"
    }

    @ViewBuilder
    private func stepRow(_ step: OnboardingStep, isNext: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.m) {
            Image(systemName: step.isDone ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 15))
                .foregroundStyle(step.isDone ? AnyShapeStyle(.green) : AnyShapeStyle(.tertiary))
                .frame(width: 18)
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text(step.title)
                    .font(Theme.Font.body.weight(step.isDone ? .regular : .medium))
                    .foregroundStyle(step.isDone ? .secondary : .primary)
                // Finished steps fold away so the next one stays in focus.
                if !step.isDone {
                    Text(step.detail)
                        .font(Theme.Font.small)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if step.id == "back" {
                        KeyboardShortcuts.Recorder(String(localized: "Jump back:"), name: .jumpBack)
                    } else if let action = step.action {
                        if isNext {
                            Button(action, action: step.perform).buttonStyle(.borderedProminent)
                        } else {
                            Button(action, action: step.perform).buttonStyle(.bordered)
                        }
                    }
                }
            }
        }
    }
}
