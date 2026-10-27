# Primal Rift on iPhone

Target: iPhone 16 Pro Max, landscape, touch. Status as of 2026-10-27:
the project is set up for iOS and the touch controls and finishers are
tested on a Mac, but **no iOS build has been exported, built in Xcode or
run on an iPhone yet**. The development Mac had no Xcode, no Godot export
templates and no signing identity. The steps below are what's left.

## What is in place

| Area | Status |
|---|---|
| Renderer | Mobile renderer (Metal), unchanged. It is Godot's renderer for iOS, so nothing was switched or removed. |
| Export preset | `iOS` in `export_presets.cfg`: arm64, iOS 16.0 minimum, exports an **Xcode project** (`application/export_project_only`) so signing happens in Xcode. Team ID left blank on purpose (no credentials in the repo). |
| Texture import | ETC2/ASTC import enabled (Godot refuses to export to iOS without it). |
| Display | Landscape (sensor: either way up), status bar and home indicator hidden, system edge gestures deferred, 60 Hz (ProMotion's 120 Hz is off to save battery and heat until on-device numbers say otherwise). |
| Safe areas | `src/ui/safe_area.gd` reads the notch / Dynamic Island / home-indicator insets. The field HUD, touch controls, battle HUD, menus and dialogue stay inside them. Full-screen effects (cut-ins, letterbox, results) stay full-bleed. |
| Touch | Floating move stick (rim = sprint), drag right half for camera, double-tap to recentre, context **TAP/HOLD** button that appears only next to something you can use, Map / Team / Journal / Menu buttons. Battles: tap a card to play it, **RUN** and **MENU** buttons, tap to skip a finisher. Multi-touch. Taps on menus use Godot's touch-to-mouse emulation. |
| Haptics | `Game.rumble()` plays `Input.vibrate_handheld` when the touchscreen is in use. |
| Defaults | First launch on a phone: render scale 0.75, low shadows (see Performance). Saved settings always win. |
| Frame-time overlay | Settings > Display > **Show frame time**: FPS, frame time, render CPU and GPU time, 3D resolution. |

`godot --headless --path . --export-debug iOS build/ios/PrimalRift.ipa` was
run on this Mac and failed with only one error: no iOS export template at
`~/Library/Application Support/Godot/export_templates/4.7.2.stable/ios.zip`.
Godot may check more (team ID, icons) once a template exists.

## Performance (measured on the Mac, not the phone)

`tools/scene_profile.gd` renders the real field and battle scenes into an
offscreen 2868×1320 view (the iPhone 16 Pro Max's landscape resolution)
and times frames including GPU work. Apple M2 MacBook Air, 2026-10-27:

| Scene | 1.0 scale, shadows medium | 0.75, medium | 0.75, low | 0.67, low |
|---|---|---|---|---|
| Field: Verdant Basin | 8.52 ms | 5.95 ms | 6.19 ms | 5.03 ms |
| Field: Ember Caldera | 11.12 ms | 7.10 ms | 6.85 ms | 5.77 ms |
| Battle: Shattered Mesa | 4.87 ms | 3.56 ms | 3.55 ms | 3.04 ms |

Render scale is the only setting that moves the number much (30–36% at
0.75). Shadow quality and glow change it by under 5%. Low shadows are still
the phone default because they halve the shadow atlas and turn off MSAA,
which saves memory. An iPhone's GPU and thermal limits differ from an M2,
so these numbers rank the settings; they don't predict the phone's frame
rate. Check it on the device with the overlay.

Rerun: `godot --path . --resolution 320x180 -s res://tools/scene_profile.gd`

## Steps to get it onto your iPhone

1. **Free disk space.** Xcode needs roughly 40 GB including the iOS
   platform. This Mac had 9.2 GB free.
2. **Install Xcode** from the App Store, open it once, then in Terminal:
   ```
   sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
   sudo xcodebuild -license accept
   xcodebuild -runFirstLaunch
   xcodebuild -downloadPlatform iOS
   ```
3. **Install the Godot 4.7.2 export templates.** Open the project in the
   Godot editor (`godot --path ~/primal-rift -e`), then Editor > Manage
   Export Templates > Download and Install. They must be exactly
   4.7.2.stable.
4. **Sign in to Xcode** with your Apple ID: Xcode > Settings > Accounts > +.
   A free account is enough for your own phone (the app then expires after
   7 days and needs a rebuild). Note your **Team ID** (shown there, or at
   developer.apple.com > Membership for a paid account).
5. **Set the team and a unique bundle ID** in the Godot editor: Project >
   Export > iOS > App Store Team ID = your Team ID; Bundle Identifier =
   something only you use, e.g. `com.yourname.primalrift`. Save. Don't
   commit your Team ID if the repository is public.
6. **Export the Xcode project:**
   ```
   cd ~/primal-rift
   mkdir -p build/ios
   godot --headless --path . --export-debug "iOS" build/ios/PrimalRift.ipa
   ```
   This writes `build/ios/PrimalRift.xcodeproj` (project-only export).
7. **Prepare the iPhone:** connect it by cable, tap Trust, then turn on
   Settings > Privacy & Security > **Developer Mode** and restart when asked.
8. **Build and run:** open `build/ios/PrimalRift.xcodeproj`, select the
   PrimalRift target > Signing & Capabilities > tick *Automatically manage
   signing* and pick your team. Choose your iPhone as the run destination
   and press ⌘R.
9. With a free account, the first launch is blocked until you trust it:
   Settings > General > VPN & Device Management > your Apple ID > Trust.

## What to check on the phone

None of this has been verified yet:

- Starts in landscape both ways up; nothing sits under the Dynamic Island
  or the home indicator in the field, battles, menus and dialogue.
- Stick, camera drag and the TAP/HOLD button at the same time (walk while
  turning; hold to dig at a fossil site).
- Card taps, RUN, MENU; tapping skips a finisher.
- Haptics on hits and finishers (Settings > Vibration).
- Settings > Show frame time in Ember Caldera (the heaviest scene): note FPS
  and GPU ms, and again after 10 minutes of play (heat). If it can't hold 60,
  lower Render scale in Settings and tell me the numbers.
- First-frame hitches when entering a region (shader compilation) — seen on
  the Mac too.
