//
//  ContentView.swift
//  mixer
//
//  Created by Bryan Diniz on 12/04/26.
//

import SwiftUI

/// Panel shown from the menu bar, laid out like the system's own Sound menu.
struct ContentView: View {
    @ObservedObject var viewModel: MixerViewModel
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            systemVolume
            Divider()
            outputDevices
            Divider()
            apps

            if let warning = viewModel.warningMessage {
                Divider()
                warningView(warning)
            }

            Divider()
            footer
        }
        .padding(14)
        .frame(width: 300)
        .onAppear { viewModel.refresh() }
    }

    // MARK: - Sections

    private var systemVolume: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Sound")
                .font(.headline)

            VolumeSlider(
                label: "System volume",
                value: viewModel.systemVolume,
                onChange: viewModel.setSystemVolume
            )
            .disabled(!viewModel.isSystemVolumeControllable)
        }
    }

    private var outputDevices: some View {
        VStack(alignment: .leading, spacing: 2) {
            SectionTitle("Output")

            ForEach(viewModel.outputDevices) { device in
                OutputDeviceRow(device: device, isSelected: device.id == viewModel.selectedOutputDeviceID) {
                    viewModel.selectOutputDevice(device.id)
                }
            }
        }
    }

    private var apps: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("Apps")

            if viewModel.appSessions.isEmpty {
                Text("No apps are playing sound")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else if viewModel.appSessions.count > Self.maximumVisibleApps {
                // A menu bar panel sizes itself to its content, so scrolling needs a fixed height.
                // The extra half row hints that there is more below.
                ScrollView {
                    appRows
                }
                .frame(height: (CGFloat(Self.maximumVisibleApps) + 0.5) * AppVolumeRow.height)
            } else {
                appRows
            }
        }
    }

    private static let maximumVisibleApps = 6

    private var appRows: some View {
        VStack(spacing: 0) {
            ForEach(viewModel.appSessions) { session in
                AppVolumeRow(session: session) { viewModel.setAppVolume($0, for: session) }
            }
        }
    }

    private func warningView(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
                .symbolRenderingMode(.multicolor)
                .fixedSize(horizontal: false, vertical: true)

            if viewModel.needsAudioCapturePermission {
                Link("Open Privacy Settings…", destination: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                    .font(.caption)
            }
        }
    }

    private var footer: some View {
        HStack {
            Button("Settings…", action: showSettings)
            .keyboardShortcut(",")

            Spacer()

            Button("Quit") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.primary)
    }

    /// Menu bar apps are not active, and macOS may decline the activation request, so the
    /// window is also ordered front explicitly. Settings is the only titled window in the app.
    private func showSettings() {
        NSApp.activate()
        openSettings()
        DispatchQueue.main.async {
            NSApp.windows.first { $0.isVisible && $0.styleMask.contains(.titled) }?.orderFrontRegardless()
        }
    }
}

// MARK: - Components

private struct SectionTitle: View {
    private let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
    }
}

private struct VolumeSlider: View {
    let label: LocalizedStringKey
    let value: Float
    let onChange: (Float) -> Void

    var body: some View {
        Slider(
            value: Binding(get: { Double(value) }, set: { onChange(Float($0)) }),
            in: 0...1
        ) {
            Text(label)
        } minimumValueLabel: {
            Image(systemName: "speaker.fill").foregroundStyle(.secondary)
        } maximumValueLabel: {
            Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
        }
        .labelsHidden()
        .accessibilityLabel(label)
    }
}

private struct OutputDeviceRow: View {
    let device: AudioDevice
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: device.kind.symbolName)
                    .font(.system(size: 12))
                    .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                    .frame(width: 26, height: 26)
                    .background(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: .circle)

                Text(device.name)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.vertical, 3)
            .padding(.horizontal, 6)
            .background(isHovering ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 6))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -6)
        .onHover { isHovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct AppVolumeRow: View {
    static let height: CGFloat = 46

    let session: AppAudioSession
    let onChange: (Float) -> Void

    var body: some View {
        HStack(spacing: 8) {
            icon
                .resizable()
                .frame(width: 26, height: 26)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(session.displayName)
                        .lineLimit(1)
                    Spacer()
                    Text(Double(session.volume), format: .percent.precision(.fractionLength(0)))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                Slider(value: Binding(get: { Double(session.volume) }, set: { onChange(Float($0)) }), in: 0...1)
                    .controlSize(.small)
                    .accessibilityLabel("\(session.displayName) volume")
            }
        }
        .frame(height: Self.height)
        .disabled(!session.isControllable)
    }

    private var icon: Image {
        if let image = NSRunningApplication(processIdentifier: session.processIdentifier)?.icon {
            return Image(nsImage: image)
        }
        return Image(systemName: "app.dashed")
    }
}

private extension AudioDevice.Kind {
    var symbolName: String {
        switch self {
        case .builtIn: "hifispeaker.fill"
        case .bluetooth: "headphones"
        case .display: "display"
        case .airPlay: "airplay.audio"
        case .virtual: "waveform"
        case .other: "speaker.wave.2.fill"
        }
    }
}

#Preview {
    ContentView(viewModel: MixerViewModel.preview())
}
