import Foundation

enum ScrollMode: String, CaseIterable {
    case grab = "grab"
    case vectorHold = "vectorHold"
    case vectorToggle = "vectorToggle"

    var displayName: String {
        switch self {
        case .grab:
            return "Grab Scroll (Hold & Drag)"
        case .vectorHold:
            return "Vector Scroll (Hold)"
        case .vectorToggle:
            return "Vector Scroll (Click Toggle)"
        }
    }
}

final class ScrollSettings {
    private enum Keys {
        static let isEnabled = "MiddleScroll.isEnabled"
        static let mode = "MiddleScroll.mode"
        static let speedMultiplier = "MiddleScroll.speedMultiplier"
        static let invertDirection = "MiddleScroll.invertDirection"
        static let horizontalScrollEnabled = "MiddleScroll.horizontalScrollEnabled"
        static let inertiaEnabled = "MiddleScroll.inertiaEnabled"
        static let dragThreshold = "MiddleScroll.dragThreshold"
        static let vectorDeadzone = "MiddleScroll.vectorDeadzone"
        static let linearWheelEnabled = "MiddleScroll.linearWheelEnabled"
        static let wheelStepPixels = "MiddleScroll.wheelStepPixels"
        static let smoothWheelEnabled = "MiddleScroll.smoothWheelEnabled"
        static let reverseWheelDirection = "MiddleScroll.reverseWheelDirection"
    }

    static let speedPresets: [(label: String, value: Double)] = [
        ("0.5x (Slow)", 0.5),
        ("1.0x (Normal)", 1.0),
        ("1.5x (Medium)", 1.5),
        ("2.0x (Fast)", 2.0),
        ("3.0x (Very Fast)", 3.0),
    ]

    static let wheelStepPresets: [(label: String, value: Double)] = [
        ("Small (28 px)", 28.0),
        ("Medium (48 px)", 48.0),
        ("Large (72 px)", 72.0),
        ("Extra Large (108 px)", 108.0),
        ("Huge (150 px)", 150.0),
    ]

    private let defaults: UserDefaults
    var onChange: (() -> Void)?

    var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Keys.isEnabled)
            onChange?()
        }
    }

    var mode: ScrollMode {
        didSet {
            defaults.set(mode.rawValue, forKey: Keys.mode)
            onChange?()
        }
    }

    var speedMultiplier: Double {
        didSet {
            defaults.set(speedMultiplier, forKey: Keys.speedMultiplier)
            onChange?()
        }
    }

    var invertDirection: Bool {
        didSet {
            defaults.set(invertDirection, forKey: Keys.invertDirection)
            onChange?()
        }
    }

    var horizontalScrollEnabled: Bool {
        didSet {
            defaults.set(horizontalScrollEnabled, forKey: Keys.horizontalScrollEnabled)
            onChange?()
        }
    }

    var inertiaEnabled: Bool {
        didSet {
            defaults.set(inertiaEnabled, forKey: Keys.inertiaEnabled)
            onChange?()
        }
    }

    var dragThreshold: Double {
        didSet {
            defaults.set(dragThreshold, forKey: Keys.dragThreshold)
            onChange?()
        }
    }

    var vectorDeadzone: Double {
        didSet {
            defaults.set(vectorDeadzone, forKey: Keys.vectorDeadzone)
            onChange?()
        }
    }

    var linearWheelEnabled: Bool {
        didSet {
            defaults.set(linearWheelEnabled, forKey: Keys.linearWheelEnabled)
            onChange?()
        }
    }

    var wheelStepPixels: Double {
        didSet {
            defaults.set(wheelStepPixels, forKey: Keys.wheelStepPixels)
            onChange?()
        }
    }

    var smoothWheelEnabled: Bool {
        didSet {
            defaults.set(smoothWheelEnabled, forKey: Keys.smoothWheelEnabled)
            onChange?()
        }
    }

    var reverseWheelDirection: Bool {
        didSet {
            defaults.set(reverseWheelDirection, forKey: Keys.reverseWheelDirection)
            onChange?()
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Keys.isEnabled: true,
            Keys.mode: ScrollMode.grab.rawValue,
            Keys.speedMultiplier: 1.5,
            Keys.invertDirection: false,
            Keys.horizontalScrollEnabled: true,
            Keys.inertiaEnabled: true,
            Keys.dragThreshold: 4.0,
            Keys.vectorDeadzone: 12.0,
            Keys.linearWheelEnabled: true,
            Keys.wheelStepPixels: 48.0,
            Keys.smoothWheelEnabled: false,
            Keys.reverseWheelDirection: false,
        ])

        self.isEnabled = defaults.bool(forKey: Keys.isEnabled)
        let rawMode = defaults.string(forKey: Keys.mode) ?? ScrollMode.grab.rawValue
        self.mode = ScrollMode(rawValue: rawMode) ?? .grab
        self.speedMultiplier = defaults.double(forKey: Keys.speedMultiplier)
        self.invertDirection = defaults.bool(forKey: Keys.invertDirection)
        self.horizontalScrollEnabled = defaults.bool(forKey: Keys.horizontalScrollEnabled)
        self.inertiaEnabled = defaults.bool(forKey: Keys.inertiaEnabled)
        self.dragThreshold = defaults.double(forKey: Keys.dragThreshold)
        self.vectorDeadzone = defaults.double(forKey: Keys.vectorDeadzone)
        self.linearWheelEnabled = defaults.bool(forKey: Keys.linearWheelEnabled)
        self.wheelStepPixels = defaults.double(forKey: Keys.wheelStepPixels)
        self.smoothWheelEnabled = defaults.bool(forKey: Keys.smoothWheelEnabled)
        self.reverseWheelDirection = defaults.bool(forKey: Keys.reverseWheelDirection)
    }
}

struct ScrollMath {
    static let maxVectorSpeed: Double = 6000.0
    static let inertiaStopThreshold: Double = 15.0

    /// Converts mouse pointer delta (dx, dy in screen coordinates where +dy is down)
    /// into CoreGraphics pixel scroll deltas (positive wheel1 scrolls up / moves content down,
    /// positive wheel2 scrolls left / moves content right).
    static func grabScrollDelta(
        dx: Double,
        dy: Double,
        speed: Double,
        invert: Bool,
        horizontal: Bool
    ) -> (scrollX: Double, scrollY: Double) {
        let sign = invert ? -1.0 : 1.0
        let scrollY = dy * speed * sign
        let scrollX = horizontal ? (dx * speed * sign) : 0.0
        return (scrollX, scrollY)
    }

    /// Computes continuous scroll velocity (pixels/sec) from cursor offset relative to anchor.
    /// Moving cursor below anchor (+offsetY) scrolls down (-vy).
    /// Moving cursor right of anchor (+offsetX) scrolls right (-vx).
    static func vectorScrollVelocity(
        offsetX: Double,
        offsetY: Double,
        deadzone: Double,
        speed: Double,
        horizontal: Bool
    ) -> (vx: Double, vy: Double) {
        let effectiveX = horizontal ? offsetX : 0.0
        let dist = hypot(effectiveX, offsetY)
        guard dist > deadzone, dist > 0 else {
            return (0.0, 0.0)
        }

        let pastDeadzone = dist - deadzone
        let rawMagnitude = (pastDeadzone * 4.5 + pow(pastDeadzone, 1.65) * 0.45) * speed
        let magnitude = min(rawMagnitude, maxVectorSpeed)

        let vx = horizontal ? -(effectiveX / dist) * magnitude : 0.0
        let vy = -(offsetY / dist) * magnitude
        return (vx, vy)
    }

    /// Exponentially decays inertial scroll velocity over `dt` seconds.
    static func decayVelocity(
        vx: Double,
        vy: Double,
        dt: Double,
        friction: Double
    ) -> (vx: Double, vy: Double) {
        let factor = exp(-friction * max(0.0, dt))
        let nextX = vx * factor
        let nextY = vy * factor
        if hypot(nextX, nextY) < inertiaStopThreshold {
            return (0.0, 0.0)
        }
        return (nextX, nextY)
    }

    /// Normalizes a discrete mouse wheel notch to a fixed pixel step, eliminating macOS scroll acceleration.
    static func linearWheelDelta(
        rawX: Int64,
        rawY: Int64,
        stepPixels: Double,
        reverseDirection: Bool,
        shiftHeld: Bool,
        horizontal: Bool
    ) -> (scrollX: Double, scrollY: Double) {
        let signX = rawX == 0 ? 0.0 : (rawX > 0 ? 1.0 : -1.0)
        let signY = rawY == 0 ? 0.0 : (rawY > 0 ? 1.0 : -1.0)

        let dirX: Double
        let dirY: Double
        if shiftHeld && signX == 0.0 && signY != 0.0 {
            dirX = signY
            dirY = 0.0
        } else {
            dirX = horizontal ? signX : 0.0
            dirY = signY
        }

        let reverseSign = reverseDirection ? -1.0 : 1.0
        return (dirX * stepPixels * reverseSign, dirY * stepPixels * reverseSign)
    }

    /// Computes one exponential ease-out step toward the remaining linear wheel target distance.
    static func smoothWheelStep(
        remainingX: Double,
        remainingY: Double,
        dt: Double,
        rate: Double
    ) -> (stepX: Double, stepY: Double, nextRemainingX: Double, nextRemainingY: Double) {
        let fraction = 1.0 - exp(-rate * max(0.0, dt))

        let stepX: Double
        let nextX: Double
        if abs(remainingX) < 0.5 {
            stepX = remainingX
            nextX = 0.0
        } else {
            stepX = remainingX * fraction
            nextX = remainingX - stepX
        }

        let stepY: Double
        let nextY: Double
        if abs(remainingY) < 0.5 {
            stepY = remainingY
            nextY = 0.0
        } else {
            stepY = remainingY * fraction
            nextY = remainingY - stepY
        }

        return (stepX, stepY, nextX, nextY)
    }
}

struct PixelAccumulator {
    private(set) var remX: Double = 0.0
    private(set) var remY: Double = 0.0

    mutating func reset() {
        remX = 0.0
        remY = 0.0
    }

    mutating func add(dx: Double, dy: Double) -> (Int32, Int32) {
        remX += dx
        remY += dy

        let intX = Int32(remX.rounded(.towardZero))
        let intY = Int32(remY.rounded(.towardZero))

        remX -= Double(intX)
        remY -= Double(intY)

        return (intX, intY)
    }
}
