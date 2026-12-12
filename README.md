# Sound Arcade

Sound Arcade is a sound-controlled pixel-art desktop toy for macOS, Windows, and Linux. Trigger the animation with a clap, or teach it a short sound of your own. Choose Codex, Claude, or Antigravity and watch each hit add to your score.

![Ten-second Sound Arcade demo with Claude and the live token rate](assets/clap-arcade-showcase-decimals.gif)

## Install

Download the installer for your system from [GitHub Releases](https://github.com/4yuying/sound-arcade/releases). The repository is private, so sign in with an account that has access. Version 1.1.0 is packaged under the original name, **Clap Arcade**.

| System | Installer |
| --- | --- |
| macOS 15+ | Open the Apple Silicon or Intel `.dmg` and drag Clap Arcade to Applications. |
| Windows x64 | Run the `.exe` installer. |
| Linux x64 | Install the `.deb` on Debian or Ubuntu, or make the `.AppImage` executable and run it. |

The macOS build is ad hoc signed and the Windows installer is unsigned. The Linux overlay uses X11 or XWayland for positioning. The same three characters, animations, size options, trigger modes, sensitivity, and lifetime scoring are available on all platforms. Scores and trained sounds are saved locally on each device. On Windows and Linux, the built-in clap detector uses sound features and suppresses keyboard activity while the control panel has focus.

GitHub Actions builds installers on [manual runs](https://github.com/4yuying/sound-arcade/actions/workflows/installers.yml) and uploads them to GitHub Releases for version tags.

## Build and run

The native macOS build requires Xcode Command Line Tools. From the repository root, run:

```sh
./Scripts/build.sh
open "Clap Arcade.app"
```

On Windows and Linux, use Node.js 24 and run `npm ci` and `npm start` from `Portable/`.

1. Choose **Codex**, **Claude**, or **Antigravity** in the control panel. The app remembers your choice.
2. Click **Test whip** to preview the animation. Click **Enable mic** to listen for claps, then use the input meter and **Sensitivity** slider to adjust detection.
3. Click **Teach sound…** to use your own trigger. Make the same short sound three times, pausing until the sample count advances each time. The app selects **Custom sound** when training is complete. Choose **Clap** to switch back or **Teach again…** to replace the profile.
4. Drag the desktop pets to move them. Use the menu bar or system tray icon to reopen the controls.

The control panel saves your lifetime hits and play tokens across launches. The overlay shows the current session's score, last hit time, and tokens earned in the past second. The rate shows a yellow lightning bolt at 1,000 tokens per second and a red warning triangle at 2,000. A hit starts at 128 play tokens, and quick successive hits earn up to five times that amount. The app processes audio locally and stores only the learned sound's features. It runs offline.

## Tests

Run `./Scripts/check.sh` on macOS. Run `npm test` from `Portable/` for the Windows and Linux audio detectors.

## Project structure

- `Sources/` contains the AppKit overlay, SwiftUI controls, pixel art, whip animation, and AVFoundation microphone input.
- `Portable/` contains the Windows and Linux desktop app. Its animation sheets are rendered from the macOS scene with `./Scripts/export-portable-art.sh`.
- `Scripts/` contains the build and test commands.
- `Tests/` contains the automated checks.

The characters and animation were drawn in code and inspired by [The Marketing Interns' Instagram Reel](https://www.instagram.com/reel/DgjkuEIAITV/).
