import OpenBookCore
import SwiftUI

@MainActor @Observable
final class BlockPresentation {
    var block: BlockRequest?
}

struct BlockRequest {
    let id: String
    let name: String
    let blocking: Bool
    let session: Int

    var title: String {
        blocking ? L10n.text("block.confirm", name) : L10n.text("block.undoConfirm", name)
    }
}

struct BlockButton: View {
    @EnvironmentObject private var store: AppStore
    @Environment(BlockPresentation.self) private var navigation
    let id: String
    let name: String
    var compact = false
    var portrait = false

    var body: some View {
        let blocking = store.blocks.blocking(id)
        Button(role: blocking ? nil : .destructive) {
            navigation.block = BlockRequest(id: id.lowercased(), name: name, blocking: !blocking, session: store.sessionRevision)
        } label: {
            if portrait {
                Image(systemName: "lock.fill")
                    .font(.system(size: 21, weight: .medium))
                    .foregroundStyle(.red)
                    .accessibilityLabel(L10n.text("block.undoNamed", name))
            } else if compact {
                Text(L10n.text("block.undo"))
            } else if blocking {
                Label(L10n.text("block.undo"), systemImage: "lock.open")
            } else {
                Label(L10n.text("block.named", name), systemImage: "nosign")
            }
        }
        .disabled(store.blocks.pending.contains(id.lowercased()) || store.follows.busy.contains(id.lowercased())
                  || ((compact || portrait) && !blocking))
    }
}

struct BlockedAccountsView: View {
    let openProfile: (String) -> Void
    @EnvironmentObject private var store: AppStore

    var body: some View {
        let pages = store.blocks.pages
        List {
            if store.blocks.unsupported {
                Label(L10n.text("block.unsupported"), systemImage: "info.circle").foregroundStyle(.secondary)
            } else {
                let accounts = pages.items.filter { store.blocks.blocking($0.id) }
                ForEach(accounts) { person in
                    HStack(spacing: 12) {
                        Button { openProfile(person.id) } label: {
                            HStack(spacing: 12) {
                                PersonAvatarView(url: person.personAvatar, size: 44).accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(person.displayName).font(.headline)
                                    if !person.isDeleted {
                                        Text(person.handle).font(.subheadline).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(person.isDeleted)
                        BlockButton(id: person.id, name: person.displayName, compact: true)
                            .buttonStyle(.bordered)
                            .accessibilityLabel(L10n.text("block.undoNamed", person.displayName))
                    }
                }
                if pages.hasLoaded && accounts.isEmpty && pages.next == nil && pages.errorMessage == nil {
                    ContentUnavailableView(L10n.text("block.empty"), systemImage: "person.crop.circle.badge.checkmark")
                }
                if let error = pages.errorMessage {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(error).foregroundStyle(.secondary)
                        Button(pages.retryFromStart ? L10n.text("action.restart") : L10n.text("action.retry")) {
                            Task { await store.loadBlocks(reset: pages.retryFromStart) }
                        }
                        .disabled(pages.isLoading)
                    }
                } else if let next = pages.next {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .task(id: next) { await store.loadBlocks(reset: false) }
                        .id(pages.refreshRevision)
                } else if pages.isLoading {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle(L10n.text("block.title"))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        #endif
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await store.loadBlocks(reset: true) }
                } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(FeedCircleButtonStyle.navigation)
                .accessibilityLabel(L10n.text("action.refresh"))
                .disabled(pages.isLoading)
            }
            .flatBackground()
        }
        .refreshable { await store.loadBlocks(reset: true) }
        .task(id: store.blocks.revision) { await store.loadBlocks(reset: true) }
    }
}

struct BlockConfirmation: ViewModifier {
    @EnvironmentObject private var store: AppStore
    let navigation: BlockPresentation

    func body(content: Content) -> some View {
        content.alert(navigation.block?.title ?? "", isPresented: Binding(
            get: { navigation.block != nil }, set: { if !$0 { navigation.block = nil } }
        ), presenting: navigation.block) { request in
            Button(request.blocking ? L10n.text("block.action") : L10n.text("block.undo"),
                   role: request.blocking ? .destructive : nil) {
                Task { await store.changeBlock(request) }
            }
            Button(L10n.text("action.cancel"), role: .cancel) {}
        } message: { request in
            Text(request.blocking ? L10n.text("block.hint") : L10n.text("block.undoHint"))
        }
    }
}
