import SwiftUI

struct SettingsView: View {
    @ObservedObject var viewModel: MixerViewModel

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $viewModel.rememberRecentlyActiveApps) {
                    Text("Manter apps na lista")
                    Text("Mostra apps que já tocaram som, mesmo em pausa, até serem encerrados.")
                }
            }

            Section("Mixer por app") {
                Text(viewModel.mixerStatus)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
    }
}

#Preview {
    SettingsView(viewModel: MixerViewModel.preview())
}
