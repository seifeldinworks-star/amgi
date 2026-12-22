import AnkiClients
import AnkiSync
import SwiftUI
import Theme
import UI

/// The Macs in reach whose Anki runs the Amgi add-on.
struct MacSetupSection: View {
    let onConnected: () -> Void

    @State private var macs: [String] = []
    @State private var isBlocked = false

    var body: some View {
        Section {
            ForEach(macs, id: \.self) { mac in
                NavigationLink {
                    MacCodeForm(mac: mac, onConnected: onConnected)
                } label: {
                    Label(mac, systemImage: "desktopcomputer")
                }
            }
            if macs.isEmpty {
                if isBlocked {
                    Text("Anki Premium can’t look for your Mac. Turn on Wi-Fi, and allow Local Network for Anki Premium in the Settings app.", bundle: .module)
                        .amgiStatusText(.warning, font: .caption)
                } else {
                    HStack {
                        Text("Looking for your Mac…", bundle: .module)
                        Spacer()
                        ProgressView()
                    }
                }
            }
        } header: {
            Text("Anki on Your Mac", bundle: .module)
        } footer: {
            Text("Your cards, progress, images and sounds stay the same on both. Open Anki with the Amgi Sync add-on on your Mac, on the same Wi-Fi.", bundle: .module)
        }
        .task {
            for await names in MacBrowser.names() {
                macs = names ?? []
                isBlocked = names == nil
            }
        }
    }
}

/// Asks for the code that Anki shows.
private struct MacCodeForm: View {
    let mac: String
    let onConnected: () -> Void

    @State private var code = ""
    @State private var isConnecting = false
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Section {
                TextField(L("Code"), text: $code)
                    .amgiFont(.body, .monospaced)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.characters)
                    .submitLabel(.go)
                    .onSubmit(connect)
                    .disabled(isConnecting)
            } footer: {
                Text("In Anki on your Mac, choose Tools > Amgi Sync > Add a Phone. Type the code it shows.", bundle: .module)
            }

            if let errorMessage {
                Section {
                    Text(errorMessage)
                        .amgiStatusText(.danger, font: .caption)
                }
            }

            Section {
                Button(action: connect) {
                    if isConnecting {
                        ProgressView().frame(maxWidth: .infinity)
                    } else {
                        Text("Connect", bundle: .module).frame(maxWidth: .infinity)
                    }
                }
                .disabled(isConnecting || code.isEmpty)
            } footer: {
                Text("The first sync combines the cards on both. Nothing is deleted.", bundle: .module)
            }
        }
        .amgiScreenBackground()
        .navigationTitle(mac)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: isConnecting) { if isConnecting { await pair() } }
        .sensoryFeedback(.error, trigger: errorMessage) { _, new in new != nil }
    }

    private func connect() {
        if !code.isEmpty { isConnecting = true }
    }

    private func pair() async {
        errorMessage = nil
        do {
            try await SyncClient.pair(mac: mac, code: code, phoneName: UIDevice.current.name)
            onConnected()
        } catch {
            if !Task.isCancelled { errorMessage = error.localizedDescription }
        }
        isConnecting = false
    }
}
