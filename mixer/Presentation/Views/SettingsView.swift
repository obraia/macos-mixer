import SwiftUI

struct SettingsView: View {
    @ObservedObject var viewModel: MixerViewModel
    @StateObject private var loginItem = LoginItemModel()

    var body: some View {
        Form {
            Section {
                Toggle("Open at login", isOn: Binding(get: { loginItem.isEnabled }, set: loginItem.setEnabled))

                if loginItem.needsApproval {
                    LabeledContent {
                        Button("Open System Settings…", action: loginItem.openSystemSettings)
                    } label: {
                        Text("Allow Mixer in Login Items.")
                            .foregroundStyle(.secondary)
                    }
                } else if let error = loginItem.errorMessage {
                    Text(error)
                        .foregroundStyle(.secondary)
                }

                Toggle(isOn: $viewModel.rememberRecentlyActiveApps) {
                    Text("Keep apps in the list")
                    Text("Shows apps that have played sound, even while paused, until you quit them.")
                }
            }

            Section("App volumes") {
                Text(viewModel.mixerStatus)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear(perform: loginItem.refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginItem.refresh()
        }
    }
}

#Preview {
    SettingsView(viewModel: MixerViewModel.preview())
}
