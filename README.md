# SnowSaver modern port

This standalone Xcode project builds a macOS 13+ Swift screen saver and an AppKit debug harness. It does not modify the legacy `SnowSaver.saver` or the Silicon Studio project.

## Build and run

Open `SnowSaver.xcodeproj` and select **SnowSaverHarness** to run/debug in a resizable window. Use **Command-comma** to open the options sheet. **Reset to Defaults** restores the original values in the sheet; select **OK** to save them or **Cancel** to keep your current settings. Select **SnowSaver** to build the plug-in, or build both from the command line:

```sh
xcodebuild -project SnowSaver.xcodeproj -scheme SnowSaverHarness -destination 'platform=macOS' test
xcodebuild -project SnowSaver.xcodeproj -scheme SnowSaver -destination 'platform=macOS' build
```

The build products are `SnowSaverHarness.app` and `SnowSaver.saver`. The shared `SnowCore.framework` contains the simulation, Metal renderer, compiled shaders and six original PNGs. It is embedded in both products. The project references the PNGs in the adjacent legacy bundle; keep that folder in place when building. The legacy Read Me credits Scott Melchionda/Scoo Multimedia for the artwork and asks that the original software not be redistributed; this project does not copy the artwork into its source tree or change that attribution.

For local plug-in testing, copy the built `.saver` to `~/Library/Screen Savers/` (not over the legacy bundle), then select it in System Settings. Quit/reopen System Settings if it cached an older plug-in; if necessary, quit `legacyScreenSaver` as well. The plug-in and harness both use `ScreenSaverDefaults` under `com.ATH0.meta.SnowSaver`. The project uses manual ad-hoc signing and disables Hardened Runtime for local builds so macOS can load the embedded framework without a developer Team ID. For distribution, select your own signing identity and team, enable Hardened Runtime, and sign all embedded code with that team.

## Reference behavior

The original `Contents/decompiled_ghidra.txt` was used to recover the preference keys and defaults: `Snowflakes=16`, `FlakeSize=1`, `Depth=8`, `Fog=0.1`, `SkyRed=0.349`, `SkyGreen=0.514`, `SkyBlue=0.71`. The original runs at 30 fps, uses a 45-degree perspective with 0.1/100 clipping planes, generates six textures, starts at depth 6 and adds the preference depth, falls 0.1 units per frame, and assigns positive 0–4-degree tumbling speeds. The original quad is in the X/Z plane at Y=0.5 and uses additive source-alpha/one blending with depth testing disabled. The original linear fog starts at 8 and ends at depth+8. The `Fog` preference is passed as GL fog density, which OpenGL ignores in linear mode; the modern port keeps the exact default fog range but makes the slider useful (zero disables fog; higher values bring the end closer).

The Xcode project builds universal binaries (Apple Silicon and Intel). The host screen saver is a `ScreenSaverView` subclass with a directly assigned `CAMetalLayer`; it uses the framework’s animation timer and does not use `MTKView` or OpenGL. The harness uses the same renderer and a 30 fps `Timer`. The preview and full-screen views each own their simulation and Metal state.

The original fixed horizontal spawn range leaves wide margins on widescreen displays. The modern port instead keeps flake spawn positions about 5% from each side at any aspect ratio, including when the harness is resized. Large flakes can still extend into those margins; the top and bottom behavior is unchanged.
