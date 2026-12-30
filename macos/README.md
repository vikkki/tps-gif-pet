# Codex TPS Pet for macOS

A native Swift menu bar app that puts a speed-sensitive GIF next to the Codex message box. The interface follows your preferred language, with English and Chinese available.

![Codex TPS Pet responding to simulated token rates](../docs/codex-tps-pet.gif)

## Build and run

Use macOS 14 or later with Xcode Command Line Tools installed. Run these commands from the repository root. Keep the full checkout so the build can find the upstream GIFs and license.

```bash
cd macos
bash build.sh
open "Codex TPS Pet.app"
```

The build signs the app locally. Bring the Codex desktop app (`com.openai.codex`) to the front. Click the paw in the menu bar or right-click the pet to open its menu.

## Play with the cat

- **Preview Speed (8s)** runs a short demo without using any tokens.
- **Skin** lets you switch between seven built-in GIFs or choose your own. New installs start with **Loaf · Cartoon Tail**. Existing installs keep their saved choice.
- **Spin Entire Pet** rotates the whole pet. Leave it off to let just the tail spin on the default cat.
- **Show in Other Apps** keeps the pet visible when you switch away from Codex.

If the pet is in the wrong spot, drag it into place. The app tracks the frontmost Codex window. When macOS already grants Accessibility access, it can also use the focused editor’s position and size to refine placement. Otherwise it estimates the position from the window bounds.

## How the speed works

By default the app plays at 0.5× while idle. Between 5 and 80 output tokens per second it uses a square-root curve to increase playback from 0.5× to 4.5×. The transition is smoothed so small changes don’t make the animation jump.

The app reads task and usage events in recent JSONL files under `~/.codex/sessions` or `$CODEX_HOME/sessions`. These are estimates. Log updates can arrive in batches, and the latest reading may come from another session when tasks run concurrently. The app works offline, takes no screenshots, and does not store prompts or responses.

## Tests

From `macos/`, run `bash test.sh` for playback, positioning, telemetry and GIF decoding tests. Run `bash test.sh --gui` in a macOS desktop session to include the AppKit display test.

## Credits

The speed curves and five original GIFs come from [KurekouYuki/tps-gif-pet](https://github.com/KurekouYuki/tps-gif-pet). The two new skins are based on images supplied by the cat’s owner. See the [MIT license](../LICENSE) and [artwork notes](Resources/NOTICE.txt) for details. The original default GIF is for personal learning and entertainment only.
