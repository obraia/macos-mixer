import SwiftUI

struct SettingsView: View {
    @ObservedObject var viewModel: MixerViewModel
    @StateObject private var loginItem = LoginItemModel()

    var body: some View {
        Form {
            Section {
                Toggle("Abrir no login", isOn: Binding(get: { loginItem.isEnabled }, set: loginItem.setEnabled))

                if loginItem.needsApproval {
                    LabeledContent {
                        Button("Abrir Ajustes do Sistema…", action: loginItem.openSystemSettings)
                    } label: {
                        Text("Falta autorizar o Mixer em Itens de Início.")
                            .foregroundStyle(.secondary)
                    }
                } else if let error = loginItem.errorMessage {
                    Text(error)
                        .foregroundStyle(.secondary)
                }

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
        .onAppear(perform: loginItem.refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            loginItem.refresh()
        }
    }
}

#Preview {
    SettingsView(viewModel: MixerViewModel.preview())
}
