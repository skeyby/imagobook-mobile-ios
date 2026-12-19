import SwiftUI

@main
struct ImagoBookApp: App {
    @StateObject private var store = AppStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .tint(.indigo)
                #if os(macOS)
                .frame(minWidth: 360, minHeight: 540)
                #endif
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            store.videos.setSceneActive(phase == .active)
        }
    }
}

private struct RootView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        Group {
            if let credentials = store.credentials {
                PhotoTimelineView(instanceHost: credentials.instance.origin.host ?? "OpenBook", api: store.api)
                    .id(store.sessionRevision)
            } else {
                ConnectView()
            }
        }
        .alert("ImagoBook", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
            Button("OK", role: .cancel) { store.errorMessage = nil }
        } message: { Text(store.errorMessage ?? "") }
    }
}

private struct ConnectView: View {
    @EnvironmentObject private var store: AppStore
    @AppStorage("lastInstance") private var instance = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    Image(.imagoBookLogo)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 246)
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel("ImagoBook")
                        .accessibilityAddTraits(.isHeader)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Il tuo OpenBook,\nin fotografie.").font(.largeTitle.bold())
                        Text("Collega la tua istanza per vedere le foto della tua timeline.")
                            .foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Indirizzo dell’istanza").font(.headline)
                        TextField("https://social.example.org", text: $instance)
                            .textFieldStyle(.roundedBorder)
                            .autocorrectionDisabled()
                            #if os(iOS)
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)
                            #endif
                            .onSubmit { connect() }
                            .disabled(store.isConnecting)
                        Button(action: connect) {
                            HStack {
                                if store.isConnecting { ProgressView().controlSize(.small) }
                                Text(store.isConnecting ? "Collegamento…" : "Accedi con OpenBook")
                                Spacer()
                                Image(systemName: "arrow.right")
                            }.padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(instance.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.isConnecting)
                    }
                    Label("L’accesso avviene nel browser di sistema. Le credenziali della sessione sono conservate nel Portachiavi.", systemImage: "lock.shield")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(28)
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("ImagoBook")
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            #endif
        }
    }

    private func connect() { Task { await store.connect(to: instance) } }
}
