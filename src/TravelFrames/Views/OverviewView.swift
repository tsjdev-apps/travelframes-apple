import SwiftUI

struct OverviewView: View {
    @Bindable var session: DraftSession
    @AccessibilityFocusState private var creationFocused: Bool
    @State private var deletion: CollageDraft?

    private var path: Binding<[UUID]> {
        Binding(
            get: { session.activeDraft.map { [$0.id] } ?? [] },
            set: { if $0.isEmpty { session.closeDraft() } }
        )
    }

    var body: some View {
        NavigationStack(path: path) {
            VStack(spacing: 24) {
                Spacer(minLength: 0)
                if session.recentDrafts.isEmpty {
                    ContentUnavailableView {
                        Label("Your next story", systemImage: "rectangle.stack")
                    } description: {
                        Text("Create a collage to start arranging your travel memories.")
                    }
                    .accessibilityIdentifier("overview")
                } else {
                    List(session.recentDrafts) { draft in
                        HStack {
                            Button { session.open(draft) } label: {
                                HStack {
                                    if let item = draft.items.first(where: { $0.asset != nil }) {
                                        AssetThumbnail(url: session.store.thumbnailURL(item.id, draftID: draft.id))
                                            .frame(width: 64, height: 64)
                                    } else { Image(systemName: "photo.artframe").frame(width: 64, height: 64) }
                                    VStack(alignment: .leading) {
                                        Text("Collage draft")
                                        Text(draft.updatedAt, style: .date).font(.caption)
                                        Text("\(draft.assets.count) photos added").font(.caption)
                                    }
                                }
                            }
                            .accessibilityIdentifier("recentDraft.\(draft.id)")
                            .buttonStyle(.plain)
                            Spacer()
                            Button(role: .destructive) { deletion = draft } label: {
                                Label("Delete draft", systemImage: "trash").labelStyle(.iconOnly)
                            }
                            .accessibilityIdentifier("deleteDraft.\(draft.id)")
                            .buttonStyle(.borderless)
                        }
                    }
                    .listStyle(.plain)
                }
                Spacer(minLength: 0)
                Button { Task { await session.createDraft() } } label: {
                    Label("New Collage", systemImage: "plus")
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("newCollage")
                .accessibilityFocused($creationFocused)
            }
            .padding()
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .background(Color("Workspace"))
            .navigationTitle("TravelFrames")
            .navigationDestination(for: UUID.self) { id in
                if let draft = session.recentDrafts.first(where: { $0.id == id }) {
                    EditorView(session: session, draft: draft)
                }
            }
        }
        .tint(Color("AccentColor"))
        .task { await session.loadIfNeeded() }
        .confirmationDialog("Delete draft?", isPresented: Binding(get: { deletion != nil }, set: { if !$0 { deletion = nil } }), presenting: deletion) { draft in
            Button("Delete draft", role: .destructive) {
                Task { await session.delete(draft.id) }
                deletion = nil
            }
        } message: { _ in Text("The draft and its imported copies will be deleted. Source photos are kept.") }
        .alert("Unable to complete action", isPresented: Binding(get: { session.errorMessage != nil }, set: { if !$0 { session.errorMessage = nil } })) {
            Button("Close", role: .cancel) { session.errorMessage = nil }
        } message: { Text(session.errorMessage ?? "") }
        .onChange(of: session.activeDraft) { previous, current in
            if previous != nil && current == nil { creationFocused = true }
        }
    }
}

#Preview("Empty overview · German") {
    OverviewView(session: DraftSession())
        .environment(\.locale, Locale(identifier: "de"))
}
