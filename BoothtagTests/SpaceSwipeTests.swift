import CoreGraphics
import Testing
@testable import Boothtag

struct SpaceSwipeTests {
    private let layout = SpaceLayout.parse([
        rawDisplay("A", current: 2, [rawSpace(1, uuid: "one"), rawSpace(2, uuid: "two"),
                                     rawSpace(3, uuid: "three", type: 4), rawSpace(4, uuid: "four")])
    ], activeSpaceID: 2)

    @Test func confirmationUsesPendingSwipeOrKeyboardSelection() throws {
        var swipe = SwipeSelection()
        swipe.receive(.began(0.05), layout: layout, pointerDisplayID: nil, now: 0)
        swipe.receive(.ended(progress: 0.14, velocity: 2), layout: layout, pointerDisplayID: nil, now: 0.08)
        var exit = try #require(MissionControlExit(layout: layout, swipe: swipe, now: 0.1))
        #expect(exit.target.id == 3)
        #expect(exit.shouldPress(now: 0.1))
        exit.didPress(now: 0.1)
        #expect(!exit.shouldPress(now: 0.2))
        #expect(exit.expired(now: 0.7))
        let keyboard = layout.showing(layout.allSpaces[0])
        let keyExit = try #require(MissionControlExit(layout: keyboard, swipe: SwipeSelection(), now: 0))
        #expect(keyExit.target.id == 1)
        #expect(keyExit.shouldPress(now: 0))
        #expect(MissionControlExit(layout: SpaceLayout(), swipe: swipe, now: 0) == nil)
    }

    @Test func confirmationLocksTheTargetUntilTheFingersLift() throws {
        var swipe = SwipeSelection()
        swipe.receive(.began(0.08), layout: layout, pointerDisplayID: nil, now: 0)
        for end in [SpaceSwipe.ended(progress: -0.1, velocity: -1), .cancelled] {
            var exit = try #require(MissionControlExit(layout: layout, swipe: swipe, now: 0.05))
            exit.observe(.changed(-0.08))
            #expect(!exit.shouldPress(now: 0.1))
            #expect(exit.shouldPress(now: 1.6)) // Lost terminal event.
            exit.observe(end)
            #expect(exit.shouldPress(now: 0.15))
            #expect(exit.target.id == 3)
            exit.didPress(now: 0.15)
            exit.observe(.cancelled)
            #expect(!exit.shouldPress(now: 0.2))
        }
    }

    @Test func onlyHorizontalDockSwipesAreDecoded() throws {
        let event = try #require(CGEvent(source: nil))
        func set(_ field: UInt32, _ value: Int64) {
            event.setIntegerValueField(CGEventField(rawValue: field)!, value: value)
        }
        set(55, 30)
        set(110, 23)
        set(123, 1)
        set(132, 1)
        #expect(SpaceSwipe(event: event) == .began(0))
        set(132, 2)
        event.setDoubleValueField(CGEventField(rawValue: 124)!, value: -0.125)
        #expect(SpaceSwipe(event: event) == .changed(-0.125))
        set(132, 4)
        event.setDoubleValueField(CGEventField(rawValue: 129)!, value: -3)
        #expect(SpaceSwipe(event: event) == .ended(progress: -0.125, velocity: -3))
        set(132, 8)
        #expect(SpaceSwipe(event: event) == .cancelled)
        set(132, 128)
        #expect(SpaceSwipe(event: event) == nil)
        set(132, 1)
        set(123, 2)
        #expect(SpaceSwipe(event: event) == nil)
        set(123, 1)
        set(110, 0)
        #expect(SpaceSwipe(event: event) == nil)
        set(110, 23)
        event.type = .scrollWheel
        #expect(SpaceSwipe(event: event) == nil)
    }

    @Test func physicalTrackpadFlicksPreviewOnBeganAndStaySelectedAfterLift() {
        // Rounded from two real macOS 27.2.1 gestures, about 70 ms each.
        var swipe = SwipeSelection()
        let first = layout.showing(layout.allSpaces[0])
        swipe.receive(.began(0.0145), layout: first, pointerDisplayID: nil, now: 0)
        #expect(swipe.target?.id == 2)
        swipe.receive(.ended(progress: 0.137, velocity: 1.976), layout: first, pointerDisplayID: nil, now: 0.072)
        #expect(swipe.target?.id == 2)
        swipe.reconcile(layout: layout, now: 0.6)
        #expect(!swipe.isActive)
        swipe.receive(.began(-0.0235), layout: layout, pointerDisplayID: nil, now: 1)
        #expect(swipe.target?.id == 1)
        swipe.receive(.ended(progress: -0.111, velocity: -1.856), layout: layout, pointerDisplayID: nil, now: 1.065)
        #expect(swipe.target?.id == 1)
    }

    @Test func previewUsesTheGestureOriginAndCanBeRetracted() {
        var swipe = SwipeSelection()
        func send(_ event: SpaceSwipe) { swipe.receive(event, layout: layout, pointerDisplayID: nil, now: 0) }
        send(.changed(-0.5))
        #expect(!swipe.isActive)
        send(.began(0))
        send(.changed(-0.001))
        #expect(swipe.target == nil)
        for progress in [0.03, 0.15, 0.4] {
            send(.changed(progress))
            #expect(swipe.target?.id == 3)
        }
        send(.changed(0))
        #expect(swipe.target == nil)
        send(.changed(-0.12))
        #expect(swipe.target?.id == 1)
        send(.cancelled)
        #expect(!swipe.isActive)
        #expect(swipe.target == nil)
        send(.began(0))
        send(.changed(-0.08))
        send(.changed(0))
        send(.ended(progress: 0, velocity: 0))
        #expect(!swipe.isActive)
    }

    @Test func smallSwipesDoNotFlashBackBeforeConfirmation() {
        for (progress, velocity) in [(0.015, 0.0), (0.06, 0), (0.095, -1.0), (-0.1, 2.5)] {
            var swipe = SwipeSelection()
            let target: UInt64 = progress > 0 ? 3 : 1
            swipe.receive(.began(progress), layout: layout, pointerDisplayID: nil, now: 0)
            #expect(swipe.target?.id == target)
            swipe.receive(.ended(progress: progress, velocity: velocity), layout: layout, pointerDisplayID: nil, now: 0.2)
            swipe.reconcile(layout: layout, now: 1.15)
            #expect(swipe.target?.id == target)
            swipe.reconcile(layout: layout.showing(layout.space(withID: target)!), now: 1.25)
            #expect(!swipe.isActive)
        }
    }

    @Test func nearThresholdJitterKeepsThePreviewUntilTheFingerReturns() {
        var swipe = SwipeSelection()
        swipe.receive(.began(0.006), layout: layout, pointerDisplayID: nil, now: 0)
        for progress in [0.004, 0.005, 0.003] {
            swipe.receive(.changed(progress), layout: layout, pointerDisplayID: nil, now: 0.05)
            #expect(swipe.target?.id == 3)
        }
        swipe.receive(.changed(0.001), layout: layout, pointerDisplayID: nil, now: 0.1)
        #expect(swipe.target == nil)
    }

    @Test func successiveSwipesIgnoreIntermediateSystemValues() {
        var swipe = SwipeSelection()
        func send(_ event: SpaceSwipe) { swipe.receive(event, layout: layout, pointerDisplayID: nil, now: 0) }
        send(.began(0))
        send(.ended(progress: 0, velocity: 3))
        #expect(swipe.target?.id == 3)
        send(.began(0))
        send(.changed(-0.2))
        #expect(swipe.target?.id == 2)
        send(.cancelled)
        #expect(swipe.target?.id == 3)
        send(.began(0))
        send(.changed(0.2))
        send(.ended(progress: 0.6, velocity: 0))
        #expect(swipe.waitingForSystem)
        swipe.reconcile(layout: layout.showing(layout.allSpaces[2]), now: 0.2)
        #expect(swipe.target?.id == 4)
        swipe.reconcile(layout: layout.showing(layout.allSpaces[3]), now: 0.4)
        #expect(!swipe.isActive)
    }

    @Test func reversalWaitsForActualReturn() {
        var swipe = SwipeSelection()
        for event in [SpaceSwipe.began(0), .ended(progress: -0.6, velocity: 0), .began(0), .ended(progress: 0.6, velocity: 0)] {
            swipe.receive(event, layout: layout, pointerDisplayID: nil, now: 0)
        }
        swipe.reconcile(layout: layout, now: 0.05)
        #expect(swipe.target?.id == 2)
        swipe.reconcile(layout: layout.showing(layout.allSpaces[2]), now: 0.15)
        #expect(swipe.target?.id == 2)
        swipe.reconcile(layout: layout, now: 0.3)
        #expect(swipe.target == nil)
    }

    @Test func boundsDisplayMismatchAndTimeout() {
        var swipe = SwipeSelection()
        let first = layout.showing(layout.allSpaces[0])
        swipe.receive(.began(0), layout: first, pointerDisplayID: nil, now: 0)
        swipe.receive(.changed(-0.3), layout: first, pointerDisplayID: nil, now: 0)
        #expect(swipe.target == nil)
        swipe.receive(.changed(0.3), layout: first, pointerDisplayID: nil, now: 0)
        #expect(swipe.target?.id == 2)
        swipe.reconcile(layout: first, now: 2)
        #expect(!swipe.isActive)
        var two = layout
        two.displays.append(DisplayGroup(displayID: "B", spaces: [], currentSpaceID: nil))
        swipe.receive(.began(0), layout: two, pointerDisplayID: "B", now: 3)
        #expect(!swipe.isActive)
        swipe.receive(.began(0), layout: two, pointerDisplayID: "a", now: 3)
        swipe.receive(.ended(progress: -0.5, velocity: 0), layout: two, pointerDisplayID: nil, now: 3)
        #expect(swipe.target?.id == 1)
        swipe.reconcile(layout: two, now: 5)
        #expect(!swipe.isActive)
    }
}
