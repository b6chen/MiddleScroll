import ApplicationServices
import Cocoa
import CoreGraphics
import QuartzCore

@MainActor
final class ScrollEngine {
    static let syntheticEventMarker: Int64 = 0x4D534352 // "MSCR"
    private static let middleButtonNumber: Int64 = 2
    private static let escapeKeyCode: Int64 = 53
    private static let inertiaFriction: Double = 5.5
    private static let wheelSmoothRate: Double = 22.0

    let settings: ScrollSettings
    private let overlay = AnchorOverlayWindow()
    private let eventSource = CGEventSource(stateID: .hidSystemState)

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var permissionPollTimer: Timer?

    private(set) var hasAccessibilityPermission: Bool = false
    private(set) var isTapActive: Bool = false

    var onStateChange: (() -> Void)?

    // Interaction state
    private var isMiddleDown = false
    private var didExceedThreshold = false
    private var swallowNextToggleUp = false
    private var pressLocation: CGPoint = .zero
    private var lastLocation: CGPoint = .zero

    // Grab scroll + inertia state
    private var accumulator = PixelAccumulator()
    private var grabVelocity: (vx: Double, vy: Double) = (0.0, 0.0)
    private var lastDragTimestamp: CFTimeInterval = 0.0
    private var inertiaTimer: Timer?
    private var lastInertiaTick: CFTimeInterval = 0.0

    // Vector scroll state
    private var isVectorScrolling = false
    private var anchorPoint: CGPoint = .zero
    private var currentPointer: CGPoint = .zero
    private var vectorTimer: Timer?
    private var lastVectorTick: CFTimeInterval = 0.0

    // Linear / smooth mouse wheel state
    private var wheelRemaining: (x: Double, y: Double) = (0.0, 0.0)
    private var wheelAccumulator = PixelAccumulator()
    private var wheelSmoothTimer: Timer?
    private var lastWheelTick: CFTimeInterval = 0.0

    init(settings: ScrollSettings) {
        self.settings = settings
    }

    static func isAccessibilityTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    static func requestAccessibilityPrompt() {
        let options = ["AXTrustedCheckOptionPrompt" as CFString: kCFBooleanTrue!] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    func start() {
        hasAccessibilityPermission = Self.isAccessibilityTrusted()
        if hasAccessibilityPermission {
            installEventTap()
            permissionPollTimer?.invalidate()
            permissionPollTimer = nil
        } else {
            isTapActive = false
            startPermissionPolling()
        }
        onStateChange?()
    }

    func stop() {
        cancelAllScrolling()
        permissionPollTimer?.invalidate()
        permissionPollTimer = nil
        removeEventTap()
    }

    func cancelAllScrolling() {
        isMiddleDown = false
        didExceedThreshold = false
        swallowNextToggleUp = false
        stopInertia()
        stopVectorScroll()
        stopWheelSmooth()
        accumulator.reset()
        grabVelocity = (0.0, 0.0)
    }

    private func startPermissionPolling() {
        guard permissionPollTimer == nil else { return }
        permissionPollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let trusted = Self.isAccessibilityTrusted()
                if trusted != self.hasAccessibilityPermission {
                    self.hasAccessibilityPermission = trusted
                    if trusted {
                        self.permissionPollTimer?.invalidate()
                        self.permissionPollTimer = nil
                        self.installEventTap()
                    }
                    self.onStateChange?()
                }
            }
        }
    }

    private func installEventTap() {
        guard eventTap == nil else {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
                isTapActive = true
            }
            return
        }

        let eventMask: CGEventMask =
            (1 << CGEventType.otherMouseDown.rawValue) |
            (1 << CGEventType.otherMouseUp.rawValue) |
            (1 << CGEventType.otherMouseDragged.rawValue) |
            (1 << CGEventType.mouseMoved.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.rightMouseDown.rawValue) |
            (1 << CGEventType.scrollWheel.rawValue) |
            (1 << CGEventType.keyDown.rawValue)

        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else {
                return Unmanaged.passUnretained(event)
            }
            let engine = Unmanaged<ScrollEngine>.fromOpaque(userInfo).takeUnretainedValue()
            return MainActor.assumeIsolated {
                engine.handleEvent(type: type, event: event)
            }
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: eventMask,
            callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            isTapActive = false
            onStateChange?()
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.eventTap = tap
        self.runLoopSource = source
        self.isTapActive = true
        onStateChange?()
    }

    private func removeEventTap() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
        isTapActive = false
    }

    private func handleEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        // Always pass through our own synthetic middle clicks and synthetic scroll events
        if event.getIntegerValueField(.eventSourceUserData) == Self.syntheticEventMarker {
            return Unmanaged.passUnretained(event)
        }

        guard settings.isEnabled else {
            if isMiddleDown || isVectorScrolling || inertiaTimer != nil || wheelSmoothTimer != nil {
                cancelAllScrolling()
            }
            return Unmanaged.passUnretained(event)
        }

        // Cancel active grab inertia (and wheel smoothing on mouse clicks) on physical input
        switch type {
        case .scrollWheel, .keyDown:
            stopInertia()
        case .leftMouseDown, .rightMouseDown:
            stopInertia()
            stopWheelSmooth()
        case .otherMouseDown:
            if event.getIntegerValueField(.mouseEventButtonNumber) == Self.middleButtonNumber {
                stopInertia()
                stopWheelSmooth()
            }
        default:
            break
        }

        // Linear mouse wheel handling (leaves trackpads & Magic Mouse untouched)
        if type == .scrollWheel && settings.linearWheelEnabled {
            return handleLinearWheel(event: event)
        }

        // Handle Vector Toggle dismissal on left/right click or Escape key
        if settings.mode == .vectorToggle && isVectorScrolling {
            switch type {
            case .leftMouseDown, .rightMouseDown:
                stopVectorScroll()
                return Unmanaged.passUnretained(event)
            case .keyDown:
                if event.getIntegerValueField(.keyboardEventKeycode) == Self.escapeKeyCode {
                    stopVectorScroll()
                    return nil
                }
            default:
                break
            }
        }

        // Ignore otherMouse events that aren't the middle button (button 2), e.g., side buttons 3/4
        if type == .otherMouseDown || type == .otherMouseUp || type == .otherMouseDragged {
            if event.getIntegerValueField(.mouseEventButtonNumber) != Self.middleButtonNumber {
                return Unmanaged.passUnretained(event)
            }
        }

        switch settings.mode {
        case .grab:
            return handleGrabMode(type: type, event: event)
        case .vectorHold:
            return handleVectorHoldMode(type: type, event: event)
        case .vectorToggle:
            return handleVectorToggleMode(type: type, event: event)
        }
    }

    // MARK: - Grab Scroll Mode

    private func handleGrabMode(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        switch type {
        case .otherMouseDown:
            isMiddleDown = true
            didExceedThreshold = false
            pressLocation = event.location
            lastLocation = event.location
            accumulator.reset()
            grabVelocity = (0.0, 0.0)
            lastDragTimestamp = CACurrentMediaTime()
            return nil

        case .otherMouseDragged, .mouseMoved:
            guard isMiddleDown else {
                return Unmanaged.passUnretained(event)
            }

            let rawDX = Double(event.getIntegerValueField(.mouseEventDeltaX))
            let rawDY = Double(event.getIntegerValueField(.mouseEventDeltaY))
            let dx: Double
            let dy: Double
            if rawDX != 0.0 || rawDY != 0.0 {
                dx = rawDX
                dy = rawDY
            } else {
                dx = event.location.x - lastLocation.x
                dy = event.location.y - lastLocation.y
            }
            lastLocation = event.location

            if !didExceedThreshold {
                let distFromPress = hypot(event.location.x - pressLocation.x, event.location.y - pressLocation.y)
                if distFromPress >= settings.dragThreshold {
                    didExceedThreshold = true
                }
            }

            if didExceedThreshold {
                let now = CACurrentMediaTime()
                let dt = max(0.001, now - lastDragTimestamp)
                lastDragTimestamp = now

                let delta = ScrollMath.grabScrollDelta(
                    dx: dx,
                    dy: dy,
                    speed: settings.speedMultiplier,
                    invert: settings.invertDirection,
                    horizontal: settings.horizontalScrollEnabled
                )

                let (px, py) = accumulator.add(dx: delta.scrollX, dy: delta.scrollY)
                if px != 0 || py != 0 {
                    postPixelScroll(dx: px, dy: py)
                }

                let instVX = delta.scrollX / dt
                let instVY = delta.scrollY / dt
                let alpha = 0.35
                grabVelocity.vx = grabVelocity.vx * (1.0 - alpha) + instVX * alpha
                grabVelocity.vy = grabVelocity.vy * (1.0 - alpha) + instVY * alpha
            }

            return nil

        case .otherMouseUp:
            guard isMiddleDown else {
                return Unmanaged.passUnretained(event)
            }
            isMiddleDown = false

            if !didExceedThreshold {
                synthesizeMiddleClick(at: event.location)
            } else if settings.inertiaEnabled {
                let sinceLastDrag = CACurrentMediaTime() - lastDragTimestamp
                if sinceLastDrag < 0.08 && hypot(grabVelocity.vx, grabVelocity.vy) > 60.0 {
                    startInertia()
                }
            }

            didExceedThreshold = false
            return nil

        default:
            return Unmanaged.passUnretained(event)
        }
    }

    // MARK: - Vector Scroll (Hold) Mode

    private func handleVectorHoldMode(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        switch type {
        case .otherMouseDown:
            isMiddleDown = true
            didExceedThreshold = false
            anchorPoint = event.location
            currentPointer = event.location
            return nil

        case .otherMouseDragged, .mouseMoved:
            guard isMiddleDown else {
                return Unmanaged.passUnretained(event)
            }
            currentPointer = event.location

            if !didExceedThreshold {
                let dist = hypot(currentPointer.x - anchorPoint.x, currentPointer.y - anchorPoint.y)
                if dist >= settings.dragThreshold {
                    didExceedThreshold = true
                    startVectorScroll(at: anchorPoint)
                }
            }
            return nil

        case .otherMouseUp:
            guard isMiddleDown else {
                return Unmanaged.passUnretained(event)
            }
            isMiddleDown = false
            stopVectorScroll()

            if !didExceedThreshold {
                synthesizeMiddleClick(at: event.location)
            }
            didExceedThreshold = false
            return nil

        default:
            return Unmanaged.passUnretained(event)
        }
    }

    // MARK: - Vector Scroll (Click Toggle) Mode

    private func handleVectorToggleMode(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        switch type {
        case .otherMouseDown:
            swallowNextToggleUp = true
            if isVectorScrolling {
                stopVectorScroll()
            } else {
                currentPointer = event.location
                startVectorScroll(at: event.location)
            }
            return nil

        case .otherMouseUp:
            if swallowNextToggleUp {
                swallowNextToggleUp = false
                return nil
            }
            return Unmanaged.passUnretained(event)

        case .mouseMoved, .otherMouseDragged:
            if isVectorScrolling {
                currentPointer = event.location
            }
            return Unmanaged.passUnretained(event)

        default:
            return Unmanaged.passUnretained(event)
        }
    }

    // MARK: - Linear Mouse Wheel

    private func handleLinearWheel(event: CGEvent) -> Unmanaged<CGEvent>? {
        // Only intercept discrete mouse wheels; leave trackpads / Magic Mouse continuous events native
        guard event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0,
              event.getIntegerValueField(.scrollWheelEventScrollPhase) == 0,
              event.getIntegerValueField(.scrollWheelEventMomentumPhase) == 0 else {
            return Unmanaged.passUnretained(event)
        }

        // Pass through zoom/shortcut modifier combinations (Cmd/Ctrl/Option + wheel)
        let flags = event.flags
        guard !flags.contains(.maskCommand),
              !flags.contains(.maskControl),
              !flags.contains(.maskAlternate) else {
            return Unmanaged.passUnretained(event)
        }

        var rawY = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        var rawX = event.getIntegerValueField(.scrollWheelEventDeltaAxis2)
        if rawY == 0 && rawX == 0 {
            rawY = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
            rawX = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)
        }
        guard rawY != 0 || rawX != 0 else {
            return Unmanaged.passUnretained(event)
        }

        let delta = ScrollMath.linearWheelDelta(
            rawX: rawX,
            rawY: rawY,
            stepPixels: settings.wheelStepPixels,
            reverseDirection: settings.reverseWheelDirection,
            shiftHeld: flags.contains(.maskShift),
            horizontal: settings.horizontalScrollEnabled
        )

        guard delta.scrollX != 0.0 || delta.scrollY != 0.0 else {
            return Unmanaged.passUnretained(event)
        }

        if settings.smoothWheelEnabled {
            if (delta.scrollY > 0.0 && wheelRemaining.y < 0.0) || (delta.scrollY < 0.0 && wheelRemaining.y > 0.0) {
                wheelRemaining.y = 0.0
            }
            if (delta.scrollX > 0.0 && wheelRemaining.x < 0.0) || (delta.scrollX < 0.0 && wheelRemaining.x > 0.0) {
                wheelRemaining.x = 0.0
            }
            wheelRemaining.x += delta.scrollX
            wheelRemaining.y += delta.scrollY
            startWheelSmooth()
        } else {
            stopWheelSmooth()
            postPixelScroll(dx: Int32(delta.scrollX.rounded()), dy: Int32(delta.scrollY.rounded()))
        }

        return nil
    }

    // MARK: - Timers & Event Synthesis

    private func startWheelSmooth() {
        guard wheelSmoothTimer == nil else { return }
        lastWheelTick = CACurrentMediaTime()
        wheelSmoothTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tickWheelSmooth()
            }
        }
    }

    private func stopWheelSmooth() {
        wheelSmoothTimer?.invalidate()
        wheelSmoothTimer = nil
        wheelRemaining = (0.0, 0.0)
        wheelAccumulator.reset()
    }

    private func tickWheelSmooth() {
        let now = CACurrentMediaTime()
        let dt = min(0.05, max(0.001, now - lastWheelTick))
        lastWheelTick = now

        let step = ScrollMath.smoothWheelStep(
            remainingX: wheelRemaining.x,
            remainingY: wheelRemaining.y,
            dt: dt,
            rate: Self.wheelSmoothRate
        )
        wheelRemaining = (step.nextRemainingX, step.nextRemainingY)

        let (px, py) = wheelAccumulator.add(dx: step.stepX, dy: step.stepY)
        if px != 0 || py != 0 {
            postPixelScroll(dx: px, dy: py)
        }

        if wheelRemaining.x == 0.0 && wheelRemaining.y == 0.0 {
            stopWheelSmooth()
        }
    }

    private func startVectorScroll(at point: CGPoint) {
        stopInertia()
        anchorPoint = point
        isVectorScrolling = true
        accumulator.reset()
        lastVectorTick = CACurrentMediaTime()
        overlay.show(atCGPoint: point, horizontalEnabled: settings.horizontalScrollEnabled)

        vectorTimer?.invalidate()
        vectorTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tickVectorScroll()
            }
        }
    }

    private func stopVectorScroll() {
        isVectorScrolling = false
        vectorTimer?.invalidate()
        vectorTimer = nil
        overlay.hide()
        accumulator.reset()
    }

    private func tickVectorScroll() {
        guard isVectorScrolling else { return }

        let now = CACurrentMediaTime()
        let dt = min(0.05, max(0.001, now - lastVectorTick))
        lastVectorTick = now

        let offsetX = currentPointer.x - anchorPoint.x
        let offsetY = currentPointer.y - anchorPoint.y

        let vel = ScrollMath.vectorScrollVelocity(
            offsetX: offsetX,
            offsetY: offsetY,
            deadzone: settings.vectorDeadzone,
            speed: settings.speedMultiplier,
            horizontal: settings.horizontalScrollEnabled
        )

        guard vel.vx != 0.0 || vel.vy != 0.0 else { return }

        let (px, py) = accumulator.add(dx: vel.vx * dt, dy: vel.vy * dt)
        if px != 0 || py != 0 {
            postPixelScroll(dx: px, dy: py)
        }
    }

    private func startInertia() {
        stopInertia()
        lastInertiaTick = CACurrentMediaTime()
        inertiaTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tickInertia()
            }
        }
    }

    private func stopInertia() {
        inertiaTimer?.invalidate()
        inertiaTimer = nil
    }

    private func tickInertia() {
        let now = CACurrentMediaTime()
        let dt = min(0.05, max(0.001, now - lastInertiaTick))
        lastInertiaTick = now

        let decayed = ScrollMath.decayVelocity(
            vx: grabVelocity.vx,
            vy: grabVelocity.vy,
            dt: dt,
            friction: Self.inertiaFriction
        )
        grabVelocity = decayed

        if decayed.vx == 0.0 && decayed.vy == 0.0 {
            stopInertia()
            return
        }

        let (px, py) = accumulator.add(dx: decayed.vx * dt, dy: decayed.vy * dt)
        if px != 0 || py != 0 {
            postPixelScroll(dx: px, dy: py)
        }
    }

    private func postPixelScroll(dx: Int32, dy: Int32) {
        guard dx != 0 || dy != 0 else { return }
        guard let event = CGEvent(
            scrollWheelEvent2Source: eventSource,
            units: .pixel,
            wheelCount: 2,
            wheel1: dy,
            wheel2: dx,
            wheel3: 0
        ) else {
            return
        }
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventMarker)
        event.post(tap: .cghidEventTap)
    }

    private func synthesizeMiddleClick(at location: CGPoint) {
        guard let down = CGEvent(
            mouseEventSource: eventSource,
            mouseType: .otherMouseDown,
            mouseCursorPosition: location,
            mouseButton: .center
        ),
        let up = CGEvent(
            mouseEventSource: eventSource,
            mouseType: .otherMouseUp,
            mouseCursorPosition: location,
            mouseButton: .center
        ) else {
            return
        }

        down.setIntegerValueField(.mouseEventButtonNumber, value: Self.middleButtonNumber)
        down.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventMarker)
        up.setIntegerValueField(.mouseEventButtonNumber, value: Self.middleButtonNumber)
        up.setIntegerValueField(.eventSourceUserData, value: Self.syntheticEventMarker)

        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }
}
