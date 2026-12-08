# KuriMouse

**A fast, native mouse configuration tool for macOS** — by Alitara Solutions.

KuriMouse sets up any mouse on a Mac: pointer speed, scrolling, buttons, gestures and
per-app / per-game profiles. On Logitech gaming mice it also changes the settings stored
**inside the mouse** (DPI stages and report rate) without needing Logitech G HUB.

It was built to fix the most common complaint about gaming mice on macOS: **stutter and
lag in games**, and to stay completely safe with competitive anti-cheat systems.

> _Kuri_ (栗) means chestnut, hence the chestnut-coloured icon.

---

## Contents

- [Features](#features)
- [Supported mice](#supported-mice)
- [Requirements](#requirements)
- [Install](#install)
- [First launch and permissions](#first-launch-and-permissions)
- [How to use it](#how-to-use-it)
- [Fixing stutter in games](#fixing-stutter-in-games)
- [Anti-cheat safety](#anti-cheat-safety)
- [Where your settings live](#where-your-settings-live)
- [Command-line tool](#command-line-tool)
- [Project layout](#project-layout)
- [Development](#development)
- [Known limits](#known-limits)
- [Uninstall](#uninstall)

---

## Features

| Area | What you can do |
|---|---|
| **Dashboard** | See every connected mouse, its brand, connection, battery, active profile and the maker's recommended app. |
| **Performance** (Logitech) | Change the report (polling) rate from 125 Hz to 8000 Hz and edit up to 5 DPI stages on a draggable chart. Saved into the mouse's onboard memory, verified after writing, and backed up first. |
| **Pointer** | Pointer speed for one mouse only, with a live graph of macOS's acceleration curve. Your trackpad is not affected. |
| **Scrolling** | Reverse the wheel without touching the trackpad, change scroll speed, and turn on **smooth scrolling** that glides like a trackpad (adjustable from snappy to floaty). |
| **Buttons & Gestures** | Remap the wheel click and side buttons (Back, Forward, Middle click, Mission Control, App windows, Show desktop, Do nothing). Hold a button and move the mouse to switch desktops or open Mission Control. |
| **Profiles** | Save named sets of settings. Switch by hand, or link a profile to apps and games so it turns on automatically while they are in front. |
| **Game Mode** | Pauses all of KuriMouse's input processing while a game is in front, so it can never add lag or be seen by anti-cheat. |
| **Smoothness Test** | Draw circles and KuriMouse measures the real report rate, timing jitter and dropped reports. |
| **Setup Check** | Finds things on your Mac that cause stutter: receiver on a hub, low display refresh rate, Hot Corners, Low Power Mode, conflicting mouse apps and their leftovers. |
| **Menu bar** | Switch profile or DPI stage, toggle Game Mode and Start at Login, without opening the window. |

## Supported mice

**Every mouse** (USB, wireless receiver or Bluetooth) gets pointer speed, scrolling, buttons,
gestures, profiles and Game Mode.

**Logitech mice using HID++ 2.0** (LIGHTSPEED, Bolt, Unifying or USB cable) additionally get
DPI stages, report rate, battery level and onboard-memory editing. Developed and tested on the
Logitech G PRO X SUPERLIGHT 2 DEX.

KuriMouse recognises these brands and tells you about the maker's own app and whether it
runs on a Mac: Logitech, Razer, SteelSeries, Corsair, HyperX, ROCCAT, ASUS ROG, MSI,
Cooler Master, ZOWIE, Glorious, Pulsar, Lamzu, Finalmouse, VAXEE, Endgame Gear, Microsoft and Apple.

> Changing DPI or report rate on non-Logitech mice needs the maker's app for now. Each brand
> uses its own private protocol.

## Requirements

- macOS 14 Sonoma or later (Apple Silicon or Intel)
- To build from source: Xcode 16 or later (Swift 6 toolchain)

## Install

### Download (easiest)

1. Go to the [latest release](https://github.com/Bagadiong/KuriMouse/releases/latest) and
   download `KuriMouse-<version>.dmg`. It runs on Apple Silicon and Intel Macs.
2. Open the downloaded file and drag **KuriMouse** onto the **Applications** folder.
3. Open KuriMouse from Applications. The first time, macOS says it can't verify the app,
   because KuriMouse isn't notarized by Apple (that needs a paid Apple Developer account).
   To open it anyway:
   - **macOS 15 or later:** click **Done**, then go to **System Settings → Privacy & Security**,
     scroll down, and click **Open Anyway** next to the KuriMouse message. Confirm once more.
   - **macOS 14:** right-click KuriMouse in Applications, choose **Open**, then **Open** again.

   You only need to do this once.

To check the download, compare its checksum with the `.sha256` file on the release page:

```bash
shasum -a 256 ~/Downloads/KuriMouse-*.dmg
```

> After updating to a new version, macOS may ask for the Accessibility permission again,
> because downloaded builds aren't signed with a fixed developer certificate. Turn KuriMouse
> off and on again in **Privacy & Security → Accessibility** if buttons or scrolling stop working.

### Build from source

```bash
git clone https://github.com/Bagadiong/KuriMouse.git
cd KuriMouse
scripts/build-app.sh --install
```

This builds a release version, signs it, and copies it to `/Applications/KuriMouse.app`.
Then open **KuriMouse** from Launchpad or the Applications folder.

Other build options:

```bash
scripts/build-app.sh            # build only, into ./build/KuriMouse.app
scripts/build-app.sh debug      # debug build
KURI_SIGN_IDENTITY=<sha1> scripts/build-app.sh --install   # pick a signing certificate
scripts/make-release.sh         # universal installer for GitHub Releases, in ./build/release
```

**About signing:** the script uses the first "Apple Development" or "Developer ID" certificate
found in your keychain (a free Apple ID in Xcode is enough to get one). With a stable
signature, macOS remembers the permissions you granted across rebuilds. Without a
certificate, the app is signed ad-hoc and works, but macOS asks for permissions again after
every rebuild.

> Start at Login only works when the app is in `/Applications`, so use `--install`.

## First launch and permissions

KuriMouse asks for permissions only when a feature needs them:

| Permission | Needed for | Where to allow |
|---|---|---|
| **Accessibility** | Button remaps, gestures, scroll direction, scroll speed and smooth scrolling | System Settings → Privacy & Security → Accessibility |
| **Input Monitoring** | The "what the mouse sends" part of the Smoothness Test | System Settings → Privacy & Security → Input Monitoring |

Pointer speed, DPI, report rate and the Dashboard work without any permission.

KuriMouse makes **no network connections**, needs no account, and collects no data.

## How to use it

### 1. Check your mouse on the Dashboard
Open KuriMouse. The Dashboard shows your mouse, how it is connected, its battery and which
profile is active. If the maker's own app (for example G HUB or Synapse) is running, quit it,
because two apps cannot control the same mouse at once.

### 2. Run the Setup Check
Go to **Setup Check** and fix anything marked with a warning. The most common cause of
stutter is a wireless receiver plugged into a hub or dock. Plug it directly into the Mac, or
use the mouse's extension cable with the receiver close to the mouse.

### 3. Set DPI and report rate (Logitech)
On **Performance**:
- Drag the slider to pick a report rate. 500–1000 Hz is a good start on a Mac.
- Drag the points on the DPI chart, or type exact values, then choose the stage the mouse
  starts on.
- Click **Save to Mouse**. KuriMouse backs up the mouse's profile, writes the new one, checks it,
  and switches the mouse to it live. Use **Show Backups** to see the saved copies.

These settings live inside the mouse, so they keep working with KuriMouse closed and on
other computers.

### 4. Pointer, scrolling and buttons
- **Pointer:** move the speed slider or drag the response line. Click **Use macOS Setting**
  (or **Use Raw 1:1** when acceleration is off) to go back to the macOS speed. Acceleration on/off is a system-wide switch that only System Settings can change;
  KuriMouse shows its state and opens the right page for you.
- **Scrolling:** reverse the wheel, change speed, and turn on smooth scrolling. Smooth
  scrolling covers the same distance as macOS, with macOS's own speed-up when you scroll
  quickly; it just glides there. Speed 1.00× matches macOS. The smoothness slider goes from
  snappy to floaty.
- **Buttons & Gestures:** pick what each button does. To use gestures, choose a gesture
  button, then hold it and move: ←/→ switch desktops, ↑ Mission Control, ↓ App windows.
  A press without moving still works as a normal click.

### 5. Profiles
On **Profiles**:
1. Click **New Profile** to create a profile (it can start as a copy of another one).
2. Give it a name and an icon.
3. Change its settings: while you edit a profile, a bar at the top of the Pointer,
   Scrolling and Buttons pages shows which profile you are changing.
4. Optional: under **Switch on automatically**, click **Add App or Game**. The menu lists installed games and
   running apps. While one of them is in front, this profile turns on by itself.

Switch profiles by hand from the toolbar, the menu-bar panel, or with **Use This Profile Now**.
**Default** is used whenever no other profile applies.

### 6. Game Mode
Turn on **Game Mode** and keep the game list up to date (Riot, Valve, Blizzard, Epic,
Activision and EA games are included). While a game is in front, KuriMouse stops processing
mouse events entirely. Only pointer speed and DPI stage from the active profile are applied,
because those are handled by macOS and the mouse itself.

### 7. Menu bar
Closing the window keeps KuriMouse running in the menu bar (no Dock icon). Click the mouse
icon to switch profile or DPI stage, toggle Game Mode, turn on **Start at Login**, open the
window or quit.

## Fixing stutter in games

1. **Receiver placement:** plug it directly into the Mac or use the extension cable. Avoid
   hubs, docks and sitting next to a webcam.
2. **Report rate:** high rates (4000–8000 Hz) make macOS process far more events. Riot
   recommends staying below 1000 Hz for League of Legends. Try 500 or 1000 Hz and compare with
   the **Smoothness Test**.
3. **Display refresh rate:** System Settings → Displays, pick the highest rate your monitor offers.
4. **Hot Corners and Low Power Mode:** turn them off while playing.
5. **Other mouse apps:** quit them, and remove their leftover background helpers. Setup Check
   finds them.
6. **Turn on Game Mode** so nothing extra runs while you play.

Since macOS 26.2, apps receive mouse movement at most once per display frame by default, so
report rates far above your screen's refresh rate mostly add work for the Mac without making
the cursor smoother.

## Anti-cheat safety

KuriMouse is designed to give anti-cheat systems (Riot Vanguard, VAC and others) nothing to
object to:

- **No macros, no rapid-fire, no recoil scripts, no timed sequences.** One press is always one action.
- **No kernel or driver extensions, no code injection, no reading other apps' memory.** Only
  public macOS APIs, running as a normal app.
- **Game Mode** switches off all input processing while a game is in front.
- Hardware settings (DPI, report rate) live inside the mouse, exactly like the maker's own app.

No tool can guarantee an anti-cheat will never flag it, because their rules are private, but
this follows the safest widely accepted approach.

## Where your settings live

| What | Location |
|---|---|
| Settings and profiles | `~/Library/Application Support/KuriMouse/settings.json` |
| Backups of the mouse's onboard profile | `~/Library/Application Support/KuriMouse/Backups/<mouse name>/` |

## Command-line tool

The `kuri` tool is used for diagnostics during development:

```bash
swift run kuri list      # every HID device, with mice and HID++ interfaces marked
swift run kuri mice      # connected mice with detected brand and maker app
swift run kuri info      # Logitech details: firmware, battery, DPI, report rate, feature list
swift run kuri raw       # live raw-report timing from the mouse
swift run kuri dpi       # read or set DPI
swift run kuri rate      # read or set report rate
swift run kuri stages    # read or set onboard DPI stages
swift run kuri pointer   # per-device pointer speed
swift run kuri checks    # the Setup Check, in the terminal
```

## Project layout

```
Sources/
  KuriCore/            Engine library, no UI
    HID/               Device discovery through IOKit
    HIDPP/             Logitech HID++ 2.0 protocol, DPI, report rate, onboard profiles
    Devices/           Brand catalog and mouse scanner
    Pointer/           Per-device pointer speed and acceleration curves
    Input/             Event tap engine, smooth scrolling, gestures, settings and profiles
    Diagnostics/       Setup checks, smoothness analysis, raw report monitor
  KuriMouseApp/        SwiftUI app: window, menu bar, panes, charts
  kuri/                Command-line diagnostics tool
Tests/KuriCoreTests/   Unit tests
Resources/             Info.plist and app icon
scripts/               build-app.sh, make-release.sh, make-icon.swift
```

## Development

```bash
swift build                      # build everything
swift test                       # run the unit tests
swift run KuriMouse              # run the app without packaging (permissions may not stick)
swift scripts/make-icon.swift Resources   # regenerate the app icon
```

Technical notes:
- The Logitech HID++ 2.0 driver is written from scratch in Swift. Features used include
  0x2202 (extended DPI), 0x8061 (report rate) and 0x8100 (onboard profiles).
- Pointer speed is set per device through `IOHIDEventSystemClient` (`HIDMouseAcceleration`).
- Button, scroll and gesture handling uses a `CGEventTap` on its own thread. Events posted by
  KuriMouse are tagged, so they are never processed twice.
- Smooth scrolling takes the pixel distance macOS has already calculated for each wheel notch
  (including macOS's scroll acceleration), multiplies it by the speed setting, and turns it
  into a short glide, posted as continuous
  (pixel-precise) scroll events at the display's refresh rate, so every app scrolls exactly
  that distance and stops cleanly at the end of a page.

## Known limits

- **Acceleration on/off and custom acceleration curves** cannot be set per mouse; macOS only
  allows this system-wide through System Settings.
- **Bluetooth report rate** is decided by the Mac (around 90–130 Hz). Use a receiver or cable
  for higher rates.
- **DPI and report rate** for non-Logitech brands need the maker's app for now.
- KuriMouse can't change how a game reads mouse input or macOS's own display pipeline.

## Uninstall

1. Turn off **Start at Login** in the menu-bar panel, then quit KuriMouse.
2. Delete `/Applications/KuriMouse.app`.
3. Optional: delete `~/Library/Application Support/KuriMouse/` to remove settings and backups.
4. Optional: remove KuriMouse from System Settings → Privacy & Security → Accessibility and Input Monitoring.

DPI and report rate stay inside the mouse after uninstalling. Restore an original profile from
the backups folder, or set the values again in the maker's app.

---

© 2026 Alitara Solutions. All rights reserved.
