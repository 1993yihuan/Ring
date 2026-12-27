[简体中文](README.md) | English

# Ring

Double-tap the same Option key on macOS and hold on the second tap to summon a radial launcher right under your cursor. Move to choose a direction, release (or click while holding) to launch apps, URLs, files, Shortcuts, system actions, or slide outward into concentric folder sub-arcs.

Free, open source, and MIT licensed.

![Ring radial launcher](docs/assets/preview.png)

Website: https://1993yihuan.github.io/Ring/

## Features

- Opens an 8-slot radial ring centered on your cursor, configurable from 3 to 8 visible slots (Slot 1 at the top, clockwise).
- Hold the trigger key, aim in any direction, and release to execute—or left-click the highlighted configured slot (including anywhere along its outer direction) while holding to launch immediately without firing twice on key release. The active slot is highlighted and its label appears at the ring center (can be toggled off in **Ring Slots → Center Label**).
- Outside the central dead zone, 360° angular sectors stay responsive both inside and beyond the ring. Empty slots show "Empty" when center labels are enabled and never launch; stopping in the center dead zone, pointing at an empty slot, pressing Esc, or right/middle-clicking always cancels cleanly.
- Flexible **Dock Resident** and **Menu-Bar-Only** modes: toggle **Show Dock Icon** and **Show Menu Bar Icon** independently in **General Settings** with built-in anti-lockout protection (disabling one locks the other toggle so at least one Settings entry point always stays accessible). Left-click the menu bar icon to open Settings or right-click for **Settings…** and **Quit Ring**.
- Supports six action types per slot, saved automatically:
  - **Apps**: Pick from installed or running apps, or browse any `.app` bundle, with automatic Bookmark / Bundle ID path self-healing (missing targets show a warning badge in Settings). Running apps can display real-time unread counts and dot badges without extra permissions (enabled by default in General Settings). When a target app is already frontmost and a previous app is running, hovering that slot switches to a Back badge and shows "Back to <Previous App>" at the center—release or click to switch back without hiding the current app (enabled by default in General Settings, no extra permissions required). **Browser Tab Second Ring**: When a slot points to a running supported browser (Safari, Chrome, Edge, Brave, Chromium, etc.), hovering it for ~40 ms expands a numbered outer ring showing up to the first 10 tabs of the front window in order, highlighting the active tab; hovering a number shows that tab's title at the ring center (falling back to "Tab N" when unavailable), and releasing or clicking a number brings the browser forward and switches to that tab. A final "New Tab" (+) button after the numbers creates and switches to a new tab in the browser's front window. Releasing on the main slot still launches/activates the browser as before. macOS asks for Automation permission (Ring controlling that browser) the first time tabs are read; if denied, or when the browser is not running or has no window, the second ring is simply not shown and normal launching is unaffected.
  - **Web URLs**: Enter any URL or bare domain (auto-completed with `https://`) or app deep link, optionally choose a preferred browser, fetch titles and favicons in the background while configuring (zero network calls when opening the ring), or customize the display name and icon.
  - **Files & Folders**: Pick any document or directory via Finder with system icons or custom icons (built-in SF Symbols + tint palettes or imported local images) and Bookmark-based path self-healing when moved or renamed. Choosing a `.app` automatically registers it as an App slot.
  - **Shortcuts**: Search and run local Apple Shortcuts with keyword filtering, custom display names, custom icons (built-in SF Symbols + tint palettes or imported local images), and double-click save—no Accessibility or Input Monitoring permissions needed.
  - **System Actions**: 6 permission-free macOS quick actions: Lock Screen (automatically falls back to Sleep Display if needed), Area Screenshot (copies selection to clipboard, Esc cancels), Toggle Appearance, Toggle Mute, Sleep Display, and Sleep.
  - **Folders (Concentric Outer Arc)**: Group up to 6 leaf items (apps, URLs, files/folders, Shortcuts, or system actions; no nested folders) with 2×2 thumbnail previews, aggregated unread badges (`99+` cap) across running apps inside the folder, and custom folder/item icons. Hover a folder slot for ~40 ms to expand a concentric outer sub-arc, slide outward to pick an item and release or click to launch, or pull inward to collapse. Near screen edges, top menu bars, the Dock, or multi-display boundaries, the outer arc automatically resolves against the screen's usable `visibleFrame` and rotates away to stay unclipped.
- Four-tab Settings window (**Ring**, **Triggers**, **General**, **About**):
  - **Ring**: Click any slot on the interactive preview ring to open the **Apps | Web URL | Quick Actions | Folder** picker, or drag `.app` bundles, files, or folders directly from Finder onto any preview slot to assign or replace; drag rows inside folders to reorder; drag icons directly on the ring to swap or move slots; missing targets display a warning badge for quick recovery; preview the opening animation; configure visible slot count (3–8), ring size preset (**Compact / Standard / Spacious**), open duration (0–2000 ms), and Center Label visibility.
  - **Triggers**: Choose Double-Tap Option, Double-Tap Command, or a custom single-modifier + key shortcut—none require Input Monitoring or Accessibility permissions.
  - **General**: Configure **Appearance** (System / Light / Dark, applied immediately across Settings and the floating ring), **Language** (System / 简体中文 / English, live switching without restart), **Configuration File** (Reveal in Finder), **Show Dock Icon**, **Show Menu Bar Icon** (mutually guarded against locking yourself out), native **Launch at Login** (`SMAppService` with a direct link to System Settings when approval is required), **Trackpad Haptic Feedback** (Force Touch detent across both main-ring slots and outer-arc folder items), **Return to Previous App**, and **Show App Badges** (enabled by default; displays unread counts and dot badges for running apps with folder aggregation).
  - **About**: Shows the current version, supports manual checks and automatic 24-hour GitHub release checks, displays subtle badges in the menu bar, Dock, and sidebar, and verifies downloaded release archives before replacing Ring (with automatic rollback on failure).
- Smooth scale-and-fade entrance and exit animations (0–2000 ms open duration, 140 ms default; 0 ms for instant display), automatically respecting macOS **Reduce Motion**.

## Download & Install

Prebuilt binaries are available for free on [GitHub Releases](https://github.com/1993yihuan/Ring/releases), and the full source code is published under the [MIT License](LICENSE).

### Choose the Right DMG

Open Apple Menu → **About This Mac** and check your chip/processor:

- **Apple M1, M2, M3, or newer**: download `Ring-<version>-apple-silicon.dmg`.
- **Intel**: download `Ring-<version>-intel.dmg`.

Requires macOS 13 (Ventura) or later.

### Install

1. Double-click the downloaded DMG to mount the disk image. The installer window displays a Retina-ready warm-ceramic guidance layout with `Ring.app` on the left and an `Applications` shortcut on the right.
2. Drag `Ring.app` onto `Applications` (or place it anywhere else you prefer).
3. Eject the disk image in Finder.
4. Ring uses ad-hoc signing without Apple notarization. On first launch, if macOS blocks the app:
   - Open **System Settings → Privacy & Security**, click **Open Anyway**, and confirm; or
   - Right-click `Ring.app` in Finder, choose **Open**, and confirm in the dialog.

Your ring configuration lives in `~/Library/Application Support/Ring`, independent of where `Ring.app` is stored, so moving or updating the app keeps your setup intact. (Source-built Demo binaries keep their data inside the repository `data/` folder.)

### First Launch

1. Open Ring from **Applications**. By default, Ring appears in both the Dock and the menu bar (you can switch to menu-bar-only mode or hide the menu bar icon in **General Settings**; closing Settings keeps Ring running in the background).
2. Double-tap the same-side Option key and hold on the second tap, move your cursor to select a slot, and release (or left-click while holding) to launch. No Input Monitoring permission is required.
3. If nothing happens, make sure both taps come from the same side (left Option twice, or right Option twice).

## Configuring Slots

1. Click the Dock icon, left-click the menu bar icon (or right-click → **Settings…**), or press `⌘,` while Settings is focused.
2. Click any slot on the preview ring to open the **Apps | Web URL | Quick Actions | Folder** picker:
   - **Apps**: Search installed/running apps or click **Browse…** to select any `.app` bundle.
   - **Web URL**: Enter a URL or domain (auto-prefixed with `https://`) or deep link, pick a browser, refresh title/favicon, and customize name/icon.
   - **Quick Actions**: Search local Apple Shortcuts, pick any of the 6 permission-free system actions, or choose any file/folder with optional custom name and SF Symbol / image icon.
   - **Folder**: Name a group and add up to 6 items; drag rows to reorder (syncing both the 2×2 preview thumbnail and clockwise outer-arc order), edit items inline, or remove items.
3. Click an existing slot on the ring to **Replace** or **Remove** it, drag icons directly around the preview ring to reorder slots, or drop `.app` bundles, files, or folders from Finder onto any preview slot to assign or replace it. Lowering **Visible Slots** (3–8) hides trailing slots without deleting their configuration.
4. Click **Preview** at the top right to test the opening animation. All changes auto-save immediately to `configuration.json` (click **Open Config Folder** to reveal it in Finder).

## Usage

### Double-Tap Option (Default)

1. Tap either Option key once, then tap the **same side** again and keep holding.
2. The ring opens at the cursor. Move toward a slot to highlight it.
3. Release Option—or **left-click** while holding Option—to launch the selected slot (or switch back to the previous app). Subsequent Option release will not trigger twice.
4. Press `Esc`, release/click over the center dead zone or an empty slot, or right/middle-click anywhere to cancel without passing clicks through to underlying windows.

### Triggers & Gestures

In **Settings → Triggers**, pick one activation mode (saved immediately to `trigger.json`):

1. **Double-Tap Option** (default).
2. **Double-Tap Command**: Same two-tap gesture using either Command key.
3. **Custom Shortcut**: Click **Record** and press **one modifier** (`⌘`, `⌃`, `⌥`, or `⇧`) plus **one regular key**. System-reserved combinations such as `⌘Space`, `⌃Space`, and `⌘Tab` are rejected. Hold both keys to open the ring, aim, and release either key (or left-click) to launch.

## FAQ

**Double-tap Option does nothing.** Both taps must be from the same side and within the double-tap window. Try quitting and relaunching Ring.

**macOS blocks the first launch.** Open **System Settings → Privacy & Security → Open Anyway**, or right-click `Ring.app` → **Open** in Finder.

**The browser tab second ring does not appear, or switching tabs fails.** Allow Ring to control the browser in **System Settings → Privacy & Security → Automation**; macOS asks the first time you hover a running browser slot. Only browsers with AppleScript tab controls are supported (Safari, Chrome, Edge, Brave, Chromium, etc.), and only the first 10 tabs of the front window are listed. If the browser is not running, has no window, or permission is denied, no second ring is shown and normal launching still works.

**How do I reopen Settings after hiding the Dock icon?** When **Show Dock Icon** is turned off, Ring automatically keeps **Show Menu Bar Icon** enabled and locks its toggle to prevent lockout. Left-click the Ring icon in the menu bar to open Settings anytime.

**Launch at Login doesn't activate.** Ring uses Apple's native `SMAppService`. When macOS requires user approval, a banner appears right below the toggle with an **Open System Settings** button leading to **General → Login Items & Extensions**.

**Where is my configuration stored?** `~/Library/Application Support/Ring/configuration.json` (or click **Open Config Folder** in Settings).

**How do I quit or uninstall?** Right-click the menu bar icon → **Quit Ring**, right-click the Dock icon → **Quit**, or press `⌘Q` while Settings is focused. Drag `Ring.app` to the Trash and optionally remove `~/Library/Application Support/Ring`.

## Known Limitations

- Ring is ad-hoc signed without an Apple Developer ID or notarization, so Gatekeeper may require manual approval after initial install or update.
- Apple Silicon and Intel builds are packaged separately; Apple Silicon builds have binary architecture verified post-build, with full on-hardware validation ongoing across macOS configurations.
- Multi-monitor scaling, sleep/wake transitions, and login-item system prompt edge cases have not all been exhaustively tested on every hardware model.

## Links

- Website: https://1993yihuan.github.io/Ring/
- Source: https://github.com/1993yihuan/Ring
- Releases: https://github.com/1993yihuan/Ring/releases
- License: [MIT](LICENSE) · Third-party attributions: [THIRD_PARTY.md](THIRD_PARTY.md)
