# Clap Arcade

Clap Arcade is a floating desktop pet. Clap your hands to make the pixel-art character crack a whip at your chosen pet. Each hit triggers comic effects, a speech bubble, and a score update.

![Ten-second Clap Arcade demo with Claude and the live token rate](assets/clap-arcade-showcase-decimals.gif)

## Install

Download the installer for your system from [GitHub Releases](https://github.com/4yuying/clap-arcade/releases). The repository is private, so sign in with an account that has access.

| System | Installer |
| --- | --- |
| macOS 15+ | Open the Apple Silicon or Intel `.dmg` and drag Clap Arcade to Applications. |
| Windows x64 | Run the `.exe` installer. |
| Linux x64 | Install the `.deb` on Debian or Ubuntu, or make the `.AppImage` executable and run it. |

The macOS build is ad hoc signed and the Windows installer is unsigned. The Linux overlay uses X11 or XWayland for positioning. The same three characters, animations, size options, trigger modes, sensitivity, and lifetime scoring are available on all platforms. Scores and trained sounds are saved locally on each device. On Windows and Linux, the built-in clap detector uses sound features and suppresses keyboard activity while the control panel has focus.

GitHub Actions builds installers on [manual runs](https://github.com/4yuying/clap-arcade/actions/workflows/installers.yml) and uploads them to GitHub Releases for version tags.

## Build and run

The native macOS build requires Xcode Command Line Tools. From the repository root, run:

```sh
./Scripts/build.sh
open "Clap Arcade.app"
```

On Windows and Linux, use Node.js 24 and run `npm ci` and `npm start` from `Portable/`.

1. Choose **Codex**, **Claude**, or **Antigravity** in the control panel. The app remembers your choice.
2. Click **Test whip** to preview the animation. To trigger it by clapping, click **Enable mic** and allow microphone access when macOS prompts you. Use the input meter and **Sensitivity** slider to adjust detection.
3. Click **Teach sound…** to use your own trigger. Make the same short sound three times, pausing until the sample count advances each time. The app saves the sound profile and selects **Custom sound** in the **Trigger** menu. You can switch back to **Clap** or use **Teach again…** to replace the profile.
4. Drag the desktop pets to move them. Use the clapping-hands menu bar icon to reopen the controls, pause the microphone, or hide the pets.

The control panel saves your lifetime hits and play tokens across launches. The overlay shows the current session's score, last hit time, and tokens earned in the past second. The rate shows a yellow lightning bolt at 1,000 tokens per second and a red warning triangle at 2,000. A hit starts at 128 play tokens, and quick successive hits earn up to five times that amount. The app processes audio locally and stores only the learned sound's features. It runs offline.

## Tests

Run `./Scripts/check.sh` on macOS. Run `npm test` from `Portable/` for the Windows and Linux audio detectors.

## Project structure

- `Sources/` contains the AppKit overlay, SwiftUI controls, pixel art, whip animation, and AVFoundation microphone input.
- `Portable/` contains the Windows and Linux desktop app. Its animation sheets are rendered from the macOS scene with `./Scripts/export-portable-art.sh`.
- `Scripts/` contains the build and test commands.
- `Tests/` contains the automated checks.

The characters and animation were drawn in code and inspired by [The Marketing Interns' Instagram Reel](https://www.instagram.com/reel/DgjkuEIAITV/).
