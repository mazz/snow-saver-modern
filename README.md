# SnowSaver modern port

This standalone Xcode project builds a macOS 13+ Swift screen saver and an AppKit debug harness.

## Build and run

Open `SnowSaver.xcodeproj` and select **SnowSaverHarness** to run/debug in a resizable window. Use **Command-comma** to open the options sheet. **Reset to Defaults** restores the original values in the sheet; select **OK** to save them or **Cancel** to keep your current settings. Select **SnowSaver** to build the plug-in, or build both from the command line:

```sh
xcodebuild -project SnowSaver.xcodeproj -scheme SnowSaverHarness -destination 'platform=macOS' test
xcodebuild -project SnowSaver.xcodeproj -scheme SnowSaver -destination 'platform=macOS' build
```

The build products are `SnowSaverHarness.app` and `SnowSaver.saver`. The shared `SnowCore.framework` contains the simulation, Metal renderer, compiled shaders and six original PNGs. It is embedded in both products. The project references the PNGs in the adjacent legacy bundle; keep that folder in place when building. The legacy Read Me credits Scott Melchionda/Scoo Multimedia for the artwork and asks that the original software not be redistributed; this project does not copy the artwork into its source tree or change that attribution.

For local plug-in testing, copy the built `.saver` to `~/Library/Screen Savers/` (not over the legacy bundle), then select it in System Settings. Quit/reopen System Settings if it cached an older plug-in; if necessary, quit `legacyScreenSaver` as well. The plug-in and harness both use `ScreenSaverDefaults` under `com.ATH0.meta.SnowSaver`. The project uses manual ad-hoc signing and disables Hardened Runtime for local builds so macOS can load the embedded framework without a developer Team ID. For distribution, select your own signing identity and team, enable Hardened Runtime, and sign all embedded code with that team.

<img width="1072" height="744" alt="Screenshot 2026-12-19 at 1 04 00 PM" src="https://github.com/user-attachments/assets/5de8a96c-69bd-4348-b81e-94e51b441280" />
