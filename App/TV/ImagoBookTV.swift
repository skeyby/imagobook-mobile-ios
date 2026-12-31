import OpenBookCore
import SwiftUI

@main
struct ImagoBookTV: App {
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            Group {
                if store.credentials != nil && !store.requiresReauthentication {
                    TVHome(api: store.api, likes: store.likes)
                        .id(store.sessionRevision)
                } else {
                    TVLogin()
                }
            }
            .environmentObject(store)
            .preferredColorScheme(.dark)
            .alert("ImagoBook", isPresented: Binding(
                get: { store.errorMessage != nil },
                set: { if !$0 { store.errorMessage = nil } }
            )) {
                Button(L10n.text("action.ok"), role: .cancel) { store.errorMessage = nil }
            } message: { Text(store.errorMessage ?? "") }
        }
    }
}

private struct TVLogin: View {
    @EnvironmentObject private var store: AppStore
    @State private var instance = ""

    var body: some View {
        ZStack {
            RadialGradient(colors: [Color(red: 0.19, green: 0.20, blue: 0.26), .black],
                           center: .top, startRadius: 0, endRadius: 1450)
                .ignoresSafeArea()
            VStack(spacing: 38) {
                Image(.imagoBookLogo)
                    .resizable().scaledToFit().frame(width: 440)
                    .accessibilityLabel("ImagoBook")
                Text(L10n.text("login.title")).font(.title2.weight(.medium))
                VStack(spacing: 26) {
                    TextField(L10n.text("login.address"), text: $instance)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit(connect)
                        .disabled(store.isConnecting)
                    Button(action: connect) {
                        HStack {
                            if store.isConnecting { ProgressView() }
                            Text(store.isConnecting ? L10n.text("login.connecting") : L10n.text("login.signIn"))
                            if !store.isConnecting { Image(systemName: "arrow.right") }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .disabled(instance.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.isConnecting)
                }
                .frame(width: 810)
                Text(L10n.text("login.intro")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func connect() {
        let domain = instance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !domain.isEmpty, !store.isConnecting else { return }
        Task { await store.connect(to: domain) }
    }
}
