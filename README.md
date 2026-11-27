# MiddleScroll

A lightweight, native macOS menu bar utility for middle-mouse-button scrolling (inspired by Smart Scroll's **Grab Scroll** and **Vector Scroll**).

## Features

- **Grab Scroll (Hold & Drag)**: Hold the middle mouse button and drag to pan documents and web pages naturally, with optional smooth momentum/inertia on release.
- **Vector Scroll (Hold)**: Hold the middle mouse button and move the cursor away from the anchor icon to continuously scroll at a speed proportional to distance.
- **Vector Scroll (Click Toggle)**: Click the middle button once to drop a floating anchor indicator and move the cursor to scroll hands-free (click left/right/middle button or press `Esc` to stop).
- **Linear Mouse Wheel**: Replaces macOS's non-linear mouse wheel acceleration with consistent fixed-pixel steps per wheel notch (`28`–`150 px`), with optional smooth wheel animation and mouse-wheel-only direction reversal (trackpads and Magic Mouse remain completely native).
- **Normal Middle-Click Preserved**: Quick middle-clicks below the 4 px drag threshold still pass through normally in Grab and Vector Hold modes (so opening/closing browser tabs works as expected).
- **Menu Bar Controls**:
  - Enable / Pause toggle (`⌘E`)
  - Mode switcher
  - Speed presets (`0.5x` – `3.0x`)
  - Invert Direction (Grab Scroll)
  - Horizontal Scrolling toggle
  - Smooth Momentum toggle
  - Linear Mouse Wheel toggle, Step Size presets, Smooth Wheel Animation, and Reverse Mouse Wheel Direction
  - Launch at Login (`SMAppService`)

## Build & Run

```bash
cd /Users/binchen/Documents/Code/MiddleScroll
chmod +x build.sh
./build.sh
open build/MiddleScroll.app
```

Optionally install into `/Applications`:

```bash
cp -R build/MiddleScroll.app /Applications/
open /Applications/MiddleScroll.app
```

## Permissions

MiddleScroll uses a global `CGEvent` tap to intercept middle-mouse-button events and emit smooth pixel scroll events. On first launch:

1. Click the **MiddleScroll** menu bar icon (triangle warning icon if permission is not yet granted).
2. Choose **Grant Accessibility Permission…**.
3. Enable **MiddleScroll** under **System Settings → Privacy & Security → Accessibility**.

MiddleScroll automatically detects when permission is granted and activates scrolling immediately.
