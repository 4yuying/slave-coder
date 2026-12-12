# Clap Arcade

Clap Arcade is a floating macOS desktop pet. Clap your hands to make the pixel-art character crack a whip at your chosen pet. Each hit triggers comic effects, a speech bubble, and a score update.

![Clap Arcade hit effect](assets/preview.png)

## Build and run

Clap Arcade requires macOS and the Xcode Command Line Tools. From the repository root, run:

```sh
./Scripts/build.sh
open "Clap Arcade.app"
```

1. Choose **Codex**, **Claude**, or **Antigravity** in the control panel. The app remembers your choice.
2. Click **Test whip** to preview the animation. To trigger it by clapping, click **Enable mic** and allow microphone access when macOS prompts you. Use the input meter and **Sensitivity** slider to adjust detection.
3. Drag the desktop pets to move them. Use the clapping-hands menu bar icon to reopen the controls, pause the microphone, or hide the pets.

The overlay shows the hit count, play tokens, and the time of the last hit. A hit starts at 128 play tokens, and quick successive hits earn up to five times that amount. Microphone audio is processed locally, and the app runs offline.

## Tests

Run `./Scripts/check.sh` to check rapid clap detection, whip timing, scoring, and dragging.

## Project structure

- `Sources/` contains the AppKit overlay, SwiftUI controls, pixel art, whip animation, and AVFoundation microphone input.
- `Scripts/` contains the build and test commands.
- `Tests/` contains the automated checks.

The characters and animation were drawn in code and inspired by [The Marketing Interns' Instagram Reel](https://www.instagram.com/reel/DgjkuEIAITV/).
