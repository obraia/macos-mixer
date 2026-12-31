# Per-app volume with process taps

Mixer uses Core Audio's public process tap API (macOS 14.2+). There is no audio driver or virtual device to install.

## How it works

1. An app at 100% is left alone. Its audio takes the normal system path.
2. Below 100%, `ProcessTapEngine` creates an `AppTap` for that app. The tap captures its audio while macOS mutes the original.
3. The tap and the output device share one private aggregate device, so input and output run on the same clock. `GainRenderer` applies the gain on the audio thread, without locks or allocations.
4. If Mixer quits or crashes, macOS removes the tap and the app plays normally again.

The engine plays each app back on the device that app is using, which is not always the system default. It also follows helper processes as they come and go, which is how browsers and Electron apps play sound.

`AppVolumeStore` saves each app's volume in the user defaults, by bundle identifier. The engine applies the saved volumes when Mixer opens, and apps at 100% are not stored.

## Project requirements

- `NSAudioCaptureUsageDescription` must be in `Config/mixer-Info.plist`. Xcode ignores this key when it is set as an `INFOPLIST_KEY_*` build setting.
- The sandbox needs the `com.apple.security.device.audio-input` entitlement (`ENABLE_RESOURCE_ACCESS_AUDIO_INPUT`).
- Without the capture permission, macOS delivers silence instead of an error. The engine detects this and the panel shows a warning.

## Undocumented function

`AppProcessResolver` uses `responsibility_get_pid_responsible_for_pid` to match helper processes to the app that owns them. It is not in Apple's public headers, so it is looked up at runtime, with matching by bundle identifier as a fallback. It could be a problem for App Store review.
