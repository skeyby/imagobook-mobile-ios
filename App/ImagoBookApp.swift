import OpenBookCore
import SwiftUI
#if os(macOS)
import AppKit
#endif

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
                .frame(minWidth: 360, minHeight: 640)
                .background(PortraitWindow())
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 432, height: 768)
        .commands { SettingsCommands() }
        #endif
        .onChange(of: scenePhase, initial: true) { _, phase in
            store.videos.setSceneActive(phase == .active)
        }
    }
}

#if os(macOS)
/// Configure only the enclosing app window, leaving sheets and panels independent.
private struct PortraitWindow: NSViewRepresentable {
    final class Anchor: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            // Let SwiftUI restore the saved frame before correcting older window sizes.
            DispatchQueue.main.async { [weak self, weak window] in
                guard let window, self?.window === window else { return }
                let ratio = NSSize(width: 9, height: 16)
                window.contentAspectRatio = ratio
                guard !window.styleMask.contains(.fullScreen) else { return }
                let size = window.contentRect(forFrameRect: window.frame).size
                let width = size.height * ratio.width / ratio.height
                guard abs(size.width - width) > 0.5 else { return }
                var frame = window.frame
                frame.size.width += width - size.width
                // Expanding a narrow saved window can push its right edge off screen.
                if let visible = window.screen?.visibleFrame, frame.maxX > visible.maxX {
                    frame.origin.x = max(visible.minX, visible.maxX - frame.width)
                }
                window.setFrame(frame, display: true)
            }
        }
    }

    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ nsView: Anchor, context: Context) {}
}
#endif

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
            Button(L10n.text("action.ok"), role: .cancel) { store.errorMessage = nil }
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
                        Text(L10n.text("login.title")).font(.largeTitle.bold())
                        Text(L10n.text("login.intro"))
                            .foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text(L10n.text("login.address")).font(.headline)
                        TextField("social.example.org", text: $instance)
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
                                Text(store.isConnecting ? L10n.text("login.connecting") : L10n.text("login.signIn"))
                                Spacer()
                                Image(systemName: "arrow.right")
                            }.padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(instance.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.isConnecting)
                    }
                    Label(L10n.text("login.privacy"), systemImage: "lock.shield")
                        .font(.footnote).foregroundStyle(.secondary)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 24) { appLinks }.fixedSize(horizontal: true, vertical: false)
                        VStack(alignment: .leading, spacing: 4) { appLinks }
                    }
                    .font(.footnote.weight(.medium))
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

    @ViewBuilder private var appLinks: some View {
        Link(destination: AppPage.privacy.url) {
            Text(L10n.text("app.privacy")).frame(minHeight: 44).contentShape(Rectangle())
        }
        Link(destination: AppPage.support.url) {
            Text(L10n.text("app.support")).frame(minHeight: 44).contentShape(Rectangle())
        }
    }

    private func connect() { Task { await store.connect(to: instance) } }
}
