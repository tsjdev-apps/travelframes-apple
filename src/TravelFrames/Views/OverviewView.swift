import SwiftUI

struct OverviewView: View {
    @Bindable var session: DraftSession
    @AccessibilityFocusState private var creationFocused: Bool
    @State private var deletion: CollageDraft?
    @State private var showingAbout = false
    @AccessibilityFocusState private var aboutFocused: Bool
    @Environment(\.dynamicTypeSize) private var textSize

    private var path: Binding<[UUID]> {
        Binding(
            get: { session.activeDraft.map { [$0.id] } ?? [] },
            set: { if $0.isEmpty { session.closeDraft() } }
        )
    }

    var body: some View {
        NavigationStack(path: path) {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 16) {
                        Image("BrandMark").resizable().scaledToFit().frame(width: 72, height: 72).accessibilityHidden(true)
                        if session.recentDrafts.isEmpty {
                            ContentUnavailableView {
                                Label("Your next story", systemImage: "rectangle.stack")
                            } description: {
                                Text("Create a collage to start arranging your travel memories.")
                            }
                            .accessibilityIdentifier("overview")
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: textSize.isAccessibilitySize ? 300 : 240), spacing: 16)], spacing: 16) {
                                ForEach(session.recentDrafts) { draft in
                                    SurfaceCard {
                                        VStack(alignment: .leading, spacing: 12) {
                                            Button { session.open(draft) } label: {
                                                VStack(alignment: .leading, spacing: 8) {
                                                    Color("Canvas")
                                                        .aspectRatio(4.0 / 3.0, contentMode: .fit)
                                                        .overlay {
                                                            if let composition = draft.composition {
                                                                CollagePreview(composition: composition, draft: draft, store: session.store)
                                                                    .aspectRatio(draft.ratio.aspect, contentMode: .fit)
                                                                    .allowsHitTesting(false).accessibilityHidden(true)
                                                            } else if let asset = draft.assets.first {
                                                                AssetThumbnail(url: session.store.thumbnailURL(asset.id, draftID: draft.id))
                                                                .accessibilityHidden(true)
                                                            } else { Image(systemName: "photo.artframe").font(.largeTitle).accessibilityHidden(true) }
                                                        }
                                                        .clipped()
                                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                                    Text("Collage draft").font(.headline)
                                                    Text(draft.updatedAt, style: .date).font(.caption).foregroundStyle(.secondary)
                                                    Text("\(draft.assets.count) photos added").font(.caption).foregroundStyle(.secondary)
                                                }
                                                .contentShape(Rectangle())
                                            }
                                            .accessibilityIdentifier("recentDraft.\(draft.id)")
                                            .buttonStyle(.plain)
                                            HStack {
                                                Spacer()
                                                Button(role: .destructive) { deletion = draft } label: {
                                                    Label("Delete draft", systemImage: "trash").labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
                                                }
                                                .accessibilityIdentifier("deleteDraft.\(draft.id)")
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(16).frame(maxWidth: 1100).frame(maxWidth: .infinity)
                }

                Button { Task { await session.createDraft() } } label: {
                    Label("New Collage", systemImage: "plus")
                        .frame(maxWidth: .infinity).padding(.vertical, 8).contentShape(Rectangle())
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("newCollage")
                .accessibilityFocused($creationFocused)
                .padding(16).frame(maxWidth: 560).frame(maxWidth: .infinity)
                .background(Color("Workspace"))
            }
            .background(Color("Workspace"))
            .navigationTitle("TravelFrames")
            .toolbar {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains(where: { $0.hasPrefix("--ui-testing-delay-thumbnail=") }) {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Load delayed preview") { ThumbnailTestGate.shared.release() }
                            .accessibilityIdentifier("testReleaseThumbnail")
                            .accessibilityValue(ThumbnailTestGate.shared.loaded ? "loaded" : "waiting")
                    }
                }
                #endif
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingAbout = true } label: { Label("About TravelFrames", systemImage: "info.circle") }
                        .accessibilityIdentifier("aboutTravelFrames").accessibilityFocused($aboutFocused)
                }
            }
            .sheet(isPresented: $showingAbout, onDismiss: { aboutFocused = true }) { AboutView() }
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
                Task { await session.delete(draft.id); creationFocused = true }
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
