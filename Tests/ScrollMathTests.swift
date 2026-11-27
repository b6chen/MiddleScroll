import Foundation

private func check(_ condition: Bool, _ message: String, file: StaticString = #file, line: UInt = #line) {
    if !condition {
        fputs("FAIL [\(file):\(line)]: \(message)\n", stderr)
        exit(1)
    }
}

private func checkClose(_ a: Double, _ b: Double, tol: Double = 1e-6, _ message: String, file: StaticString = #file, line: UInt = #line) {
    if abs(a - b) > tol {
        fputs("FAIL [\(file):\(line)]: \(message) (got \(a), expected \(b))\n", stderr)
        exit(1)
    }
}

@main
struct ScrollMathTests {
    static func main() {
        // 1. Grab scroll sign conventions
        do {
            let normal = ScrollMath.grabScrollDelta(dx: 10.0, dy: 20.0, speed: 1.5, invert: false, horizontal: true)
            checkClose(normal.scrollX, 15.0, "Normal grab scrollX")
            checkClose(normal.scrollY, 30.0, "Normal grab scrollY")

            let inverted = ScrollMath.grabScrollDelta(dx: 10.0, dy: 20.0, speed: 1.5, invert: true, horizontal: true)
            checkClose(inverted.scrollX, -15.0, "Inverted grab scrollX")
            checkClose(inverted.scrollY, -30.0, "Inverted grab scrollY")

            let verticalOnly = ScrollMath.grabScrollDelta(dx: 10.0, dy: 20.0, speed: 1.5, invert: false, horizontal: false)
            checkClose(verticalOnly.scrollX, 0.0, "Horizontal disabled zeroes scrollX")
            checkClose(verticalOnly.scrollY, 30.0, "Horizontal disabled keeps scrollY")
        }

        // 2. PixelAccumulator fractional accumulation (positive & negative)
        do {
            var acc = PixelAccumulator()
            let r1 = acc.add(dx: 0.4, dy: -0.4)
            check(r1 == (0, 0), "0.4 should not emit whole pixel yet")
            let r2 = acc.add(dx: 0.4, dy: -0.4)
            check(r2 == (0, 0), "0.8 should not emit whole pixel yet")
            let r3 = acc.add(dx: 0.4, dy: -0.4)
            check(r3 == (1, -1), "1.2 should emit (1, -1)")
            checkClose(acc.remX, 0.2, "Remainder X should be 0.2")
            checkClose(acc.remY, -0.2, "Remainder Y should be -0.2")

            acc.reset()
            checkClose(acc.remX, 0.0, "Reset zeroes remX")
            checkClose(acc.remY, 0.0, "Reset zeroes remY")
        }

        // 3. Vector scroll deadzone, direction, clamping, and vertical-only mode
        do {
            let inside = ScrollMath.vectorScrollVelocity(offsetX: 6.0, offsetY: 8.0, deadzone: 12.0, speed: 1.0, horizontal: true)
            checkClose(inside.vx, 0.0, "Inside deadzone vx == 0")
            checkClose(inside.vy, 0.0, "Inside deadzone vy == 0")

            let down = ScrollMath.vectorScrollVelocity(offsetX: 0.0, offsetY: 40.0, deadzone: 12.0, speed: 1.0, horizontal: true)
            checkClose(down.vx, 0.0, "Pure vertical offset has vx == 0")
            check(down.vy < 0.0, "Cursor below anchor (+offsetY) must produce negative vy (scroll down)")

            let up = ScrollMath.vectorScrollVelocity(offsetX: 0.0, offsetY: -40.0, deadzone: 12.0, speed: 1.0, horizontal: true)
            check(up.vy > 0.0, "Cursor above anchor (-offsetY) must produce positive vy (scroll up)")

            let right = ScrollMath.vectorScrollVelocity(offsetX: 40.0, offsetY: 0.0, deadzone: 12.0, speed: 1.0, horizontal: true)
            check(right.vx < 0.0, "Cursor right of anchor (+offsetX) must produce negative vx (scroll right)")

            let extreme = ScrollMath.vectorScrollVelocity(offsetX: 0.0, offsetY: 5000.0, deadzone: 12.0, speed: 3.0, horizontal: true)
            checkClose(abs(extreme.vy), ScrollMath.maxVectorSpeed, "Extreme offset clamps to maxVectorSpeed")

            // Vertical-only mode ignores X drift even when X > deadzone
            let vertOnlyDrift = ScrollMath.vectorScrollVelocity(offsetX: 50.0, offsetY: 5.0, deadzone: 12.0, speed: 1.0, horizontal: false)
            checkClose(vertOnlyDrift.vx, 0.0, "Vertical-only ignores X drift")
            checkClose(vertOnlyDrift.vy, 0.0, "Vertical-only applies deadzone to Y only")

            let vertOnlyActive = ScrollMath.vectorScrollVelocity(offsetX: 50.0, offsetY: 40.0, deadzone: 12.0, speed: 1.0, horizontal: false)
            checkClose(vertOnlyActive.vx, 0.0, "Vertical-only keeps vx == 0 when scrolling Y")
            check(vertOnlyActive.vy < 0.0, "Vertical-only scrolls down when Y exceeds deadzone")
        }

        // 4. Inertia decay
        do {
            var vx = 600.0
            var vy = -400.0
            var prevSpeed = hypot(vx, vy)

            for _ in 0..<10 {
                (vx, vy) = ScrollMath.decayVelocity(vx: vx, vy: vy, dt: 1.0 / 60.0, friction: 5.5)
                let speed = hypot(vx, vy)
                check(speed < prevSpeed, "Inertia speed must decrease monotonically")
                prevSpeed = speed
            }

            let stopped = ScrollMath.decayVelocity(vx: 10.0, vy: 5.0, dt: 1.0 / 60.0, friction: 5.5)
            checkClose(stopped.vx, 0.0, "Below threshold snaps vx to 0")
            checkClose(stopped.vy, 0.0, "Below threshold snaps vy to 0")
        }

        // 5. Linear mouse wheel normalization & smooth wheel stepping
        do {
            let singleTick = ScrollMath.linearWheelDelta(
                rawX: 0,
                rawY: -1,
                stepPixels: 48.0,
                reverseDirection: false,
                shiftHeld: false,
                horizontal: true
            )
            let fastTick = ScrollMath.linearWheelDelta(
                rawX: 0,
                rawY: -14,
                stepPixels: 48.0,
                reverseDirection: false,
                shiftHeld: false,
                horizontal: true
            )
            checkClose(singleTick.scrollX, 0.0, "Vertical tick has zero scrollX")
            checkClose(singleTick.scrollY, -48.0, "Single down tick moves -48 px")
            checkClose(fastTick.scrollY, -48.0, "Accelerated tick normalizes to -48 px")

            let reversed = ScrollMath.linearWheelDelta(
                rawX: 2,
                rawY: -5,
                stepPixels: 48.0,
                reverseDirection: true,
                shiftHeld: false,
                horizontal: true
            )
            checkClose(reversed.scrollX, -48.0, "Reversed horizontal tick flips sign")
            checkClose(reversed.scrollY, 48.0, "Reversed vertical tick flips sign")

            let shiftScroll = ScrollMath.linearWheelDelta(
                rawX: 0,
                rawY: -3,
                stepPixels: 72.0,
                reverseDirection: false,
                shiftHeld: true,
                horizontal: false
            )
            checkClose(shiftScroll.scrollX, -72.0, "Shift+Wheel routes to horizontal even when horizontal toggle is off")
            checkClose(shiftScroll.scrollY, 0.0, "Shift+Wheel zeroes vertical axis")

            let suppressedHoriz = ScrollMath.linearWheelDelta(
                rawX: 3,
                rawY: 1,
                stepPixels: 48.0,
                reverseDirection: false,
                shiftHeld: false,
                horizontal: false
            )
            checkClose(suppressedHoriz.scrollX, 0.0, "Horizontal disabled suppresses wheel tilt X")
            checkClose(suppressedHoriz.scrollY, 48.0, "Horizontal disabled keeps vertical Y")

            var remX = 0.0
            var remY = 48.0
            var totalY = 0.0
            for _ in 0..<40 {
                let s = ScrollMath.smoothWheelStep(remainingX: remX, remainingY: remY, dt: 1.0 / 60.0, rate: 22.0)
                totalY += s.stepY
                remX = s.nextRemainingX
                remY = s.nextRemainingY
                if remX == 0.0 && remY == 0.0 {
                    break
                }
            }
            checkClose(remY, 0.0, "Smooth wheel converges to zero remaining")
            checkClose(totalY, 48.0, "Smooth wheel sums to exact step distance")
        }

        print("All ScrollMathTests passed.")
    }
}
