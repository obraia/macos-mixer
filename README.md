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
- Xcode 26.4 or later to build

## Getting started

There is no prebuilt download yet, so you need to build it from source.

```bash
git clone https://github.com/obraia/macos-mixer.git
cd macos-mixer
open mixer.xcodeproj
```

1. In Xcode, select the **mixer** target and choose your team under **Signing & Capabilities**.
2. Press **⌘R** to run.
3. Look for the sliders icon in the menu bar. The app has no Dock icon or main window.

The first time you lower an app's volume, macOS asks for permission to record system audio. Mixer needs it to process the sound and does not save any audio. You can change it later in **System Settings > Privacy & Security > Screen & System Audio Recording**.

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

## Known limitations

- Apps below 100% play in stereo, even if the original audio has more channels.
- You may hear a short click when an app leaves or returns to 100%.

## License

Released under the [MIT License](LICENSE).
