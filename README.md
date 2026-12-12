# Clap Arcade

Clap Arcade is a floating macOS desktop pet. Clap your hands to make the pixel-art character crack a whip at your chosen pet. Each hit triggers comic effects, a speech bubble, and a score update.

![Ten-second Clap Arcade demo with Claude and the live token rate](assets/clap-arcade-showcase-decimals.gif)

## Build and run

Clap Arcade requires macOS and the Xcode Command Line Tools. From the repository root, run:

```sh
./Scripts/build.sh
open "Clap Arcade.app"
```

1. Choose **Codex**, **Claude**, or **Antigravity** in the control panel. The app remembers your choice.
2. Click **Test whip** to preview the animation. To trigger it by clapping, click **Enable mic** and allow microphone access when macOS prompts you. Use the input meter and **Sensitivity** slider to adjust detection.
3. Click **Teach sound…** to use your own trigger. Make the same short sound three times, pausing until the sample count advances each time. The app saves the sound profile and selects **Custom sound** in the **Trigger** menu. You can switch back to **Clap** or use **Teach again…** to replace the profile.
4. Drag the desktop pets to move them. Use the clapping-hands menu bar icon to reopen the controls, pause the microphone, or hide the pets.

The control panel saves your lifetime hits and play tokens across launches. The overlay shows the current session's score, last hit time, and tokens earned in the past second. The rate shows a yellow lightning bolt at 1,000 tokens per second and a red warning triangle at 2,000. A hit starts at 128 play tokens, and quick successive hits earn up to five times that amount. The app processes audio locally and stores only the learned sound's features. It runs offline.

## Tests

Run `./Scripts/check.sh` to check rapid clap detection, custom sound training, whip timing, scoring, and dragging.

## Project structure

- `Sources/` contains the AppKit overlay, SwiftUI controls, pixel art, whip animation, and AVFoundation microphone input.
- `Scripts/` contains the build and test commands.
- `Tests/` contains the automated checks.

The characters and animation were drawn in code and inspired by [The Marketing Interns' Instagram Reel](https://www.instagram.com/reel/DgjkuEIAITV/).
