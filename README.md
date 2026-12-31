# macOS Mixer

A per-app volume mixer for the macOS menu bar, built to look like the system's own Sound menu.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/panel-dark.png">
    <img src="docs/images/panel-light.png" width="300" alt="Mixer panel with the system volume, output devices, and a volume slider for each app">
  </picture>
</p>

## Features

- Set the volume of each app that is playing sound, from 0 to 100%.
- Remember each app's volume the next time you open Mixer.
- Open at login, if you turn it on in Settings.
- Change the system volume and the output device from the same panel.
- No audio driver or virtual device to install.
- Apps at 100% are not touched, and every app returns to normal when you quit Mixer.
- Follows light and dark mode.

The interface is available in English, Brazilian Portuguese, and Spanish, and follows the language of your Mac.

## Requirements

- macOS 26.4 or later
- A Mac with Apple silicon or an Intel processor

## Install

1. Download the `.dmg` file from the [latest release](https://github.com/obraia/macos-mixer/releases/latest).
2. Open it and drag **Mixer** to **Applications**.
3. Open Mixer. macOS blocks it the first time, because the app is not notarized by Apple. Close the warning.
4. Go to **System Settings > Privacy & Security**, scroll down to the message about Mixer, and click **Open Anyway**.
5. Look for the sliders icon in the menu bar. The app has no Dock icon or main window.

The first time you lower an app's volume, macOS asks for permission to record system audio. Mixer needs it to process the sound and does not save any audio. You can change it later in **System Settings > Privacy & Security > Screen & System Audio Recording**.

After an update, macOS may block Mixer or ask for the audio permission again.

## Build from source

You need Xcode 26.4 or later.

```bash
git clone https://github.com/obraia/macos-mixer.git
cd macos-mixer
open mixer.xcodeproj
```

1. In Xcode, select the **mixer** target and choose your team under **Signing & Capabilities**.
2. Press **⌘R** to run.

## How it works

Mixer uses Core Audio [process taps](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps). When you lower an app's volume, Mixer captures that app's audio, macOS mutes the original, and Mixer plays it back at the volume you chose.

See [docs/PROCESS_TAPS.md](docs/PROCESS_TAPS.md) for the details.

## Project structure

| Path | Contents |
|---|---|
| `mixer/AudioEngine` | Process taps, real-time gain, and app detection |
| `mixer/Data` | Core Audio implementation of the audio repository |
| `mixer/Domain` | Models, use cases, and repository protocol |
| `mixer/Presentation` | View model and settings window |
| `mixer/ContentView.swift` | Menu bar panel |
| `scripts/release.sh` | Builds the `.dmg` file for a release |

## Known limitations

- Apps below 100% play in stereo, even if the original audio has more channels.
- You may hear a short click when an app leaves or returns to 100%.

## License

Released under the [MIT License](LICENSE).
