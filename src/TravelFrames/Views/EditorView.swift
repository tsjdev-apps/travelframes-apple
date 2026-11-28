import SwiftUI

struct EditorView: View {
    @Bindable var session: DraftSession
    let draft: CollageDraft
    private var current: CollageDraft { session.activeDraft ?? draft }
    @State private var picker: ImportSource?
    @State private var retryID: UUID?
    @State private var pendingSelections: [ImportSelection] = []
    @State private var pendingRetryID: UUID?
    @State private var inspecting: ImportItem?
    @AccessibilityFocusState private var resultFocused: Bool
    @State private var inspectorExpanded = true
    @Environment(\.dynamicTypeSize) private var textSize

    init(session: DraftSession, draft: CollageDraft, inspectorExpanded: Bool = true) {
        self.session = session
        self.draft = draft
        _inspectorExpanded = State(initialValue: inspectorExpanded)
    }

    var body: some View {
        GeometryReader { geometry in
            let wide = EditorPresentation.usesInspector(
                width: geometry.size.width, height: geometry.size.height,
                accessibilityText: textSize.isAccessibilitySize
            )
            Group {
                if wide {
                    HStack(spacing: 0) {
                        canvas
                        if inspectorExpanded {
                            Divider()
                            toolPanel.frame(width: 300)
                        }
                    }
                } else {
                    VStack(spacing: 0) {
                        canvas
                        Divider()
                        toolPanel.frame(maxHeight: geometry.size.height * 0.48)
                    }
                }
            }
            .toolbar {
                if wide {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            inspectorExpanded.toggle()
                        } label: {
                            Label(inspectorExpanded ? "Hide tools" : "Show tools", systemImage: "sidebar.trailing")
                        }
                        .accessibilityIdentifier("toggleInspector")
                    }
                }
            }
        }
        .background(Color("Workspace"))
        .navigationTitle("New Collage")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $picker, onDismiss: pickerDismissed) { source in
            Group {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--ui-testing-import") {
                    DeterministicPicker(source: source, retrying: retryID != nil, finished: picked)
                } else { nativePicker(source) }
                #else
                nativePicker(source)
                #endif
            }
        }
        .sheet(item: $inspecting) { item in
            NavigationStack {
                if let asset = item.asset {
                    OriginalPhoto(url: session.store.originalURL(asset, draftID: draft.id))
                        .navigationTitle(Text(verbatim: item.displayName))
                        .toolbar { Button("Close") { inspecting = nil } }
                }
            }
        }
    }

    @ViewBuilder private func nativePicker(_ source: ImportSource) -> some View {
        if source == .photos {
            PhotoPicker(limit: retryID == nil ? current.remainingCapacity : 1, finished: picked)
        } else { FilesPicker(finished: picked) }
    }

    private var canvas: some View {
        Color("Canvas")
            .overlay {
                if current.assets.isEmpty {
                    ViewThatFits {
                        VStack(spacing: 12) {
                            Image(systemName: "photo.artframe").font(.largeTitle).accessibilityHidden(true)
                            Text("Your collage starts here").font(.headline)
                            Text("Choose Photos to add images.").font(.subheadline)
                        }.padding()
                        Text("Empty canvas").font(.caption).padding(8)
                    }
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.primary)
                } else {
                    GeometryReader { available in
                        let rows = max(1, Int(ceil(Double(current.assets.count) / 3)))
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0)), count: 3), spacing: 8) {
                            ForEach(current.items.filter { $0.asset != nil }) { item in
                                Button { inspecting = item } label: {
                                    AssetThumbnail(url: session.store.thumbnailURL(item.id, draftID: draft.id))
                                        .frame(maxWidth: .infinity)
                                        .frame(height: max(20, (available.size.height - 24) / CGFloat(rows) - 8))
                                }
                                .accessibilityLabel(Text(verbatim: item.displayName))
                                .accessibilityIdentifier("asset.\(item.id)")
                            }
                        }.padding(12)
                    }
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .overlay(Rectangle().stroke(.primary.opacity(0.2), lineWidth: 1))
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(current.assets.isEmpty ? "Empty collage canvas" : "Imported photos")
            .accessibilityValue(Text(verbatim: testDraftIdentity))
            .accessibilityIdentifier("canvas")
            .accessibilitySortPriority(2)
    }

    private var testDraftIdentity: String {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-testing") {
            return draft.id.uuidString
        }
        #endif
        return ""
    }

    private var toolPanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top) { toolButtons }
                    VStack(alignment: .leading) { toolButtons }
                }
                Group {
                    switch session.selectedTool {
                    case .layout:
                        Text("Layout tools will appear here when templates are available.")
                            .accessibilityIdentifier("toolDescription")
                    case .photos:
                        photoControls
                    case .style:
                        Text("Canvas style controls will be available in a later step.")
                            .accessibilityIdentifier("toolDescription")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            .padding()
        }
        .background(Color("ToolSurface"))
        .accessibilitySortPriority(1)
    }

    private func picked(_ selections: [ImportSelection]) {
        pendingSelections = selections
        pendingRetryID = retryID
        retryID = nil
        picker = nil
    }

    private func pickerDismissed() {
        let selections = pendingSelections
        let target = pendingRetryID
        pendingSelections = []
        pendingRetryID = nil
        Task {
            await session.importSelections(selections, draftID: draft.id, retryID: target)
            resultFocused = true
        }
    }

    private var photoControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(current.remainingCapacity) photo slots remaining")
            Button { retryID = nil; picker = .photos } label: { Label("From Photos", systemImage: "photo.on.rectangle") }
                .accessibilityIdentifier("fromPhotos")
                .disabled(session.isImporting || current.remainingCapacity == 0)
            Button { retryID = nil; picker = .files } label: { Label("From Files", systemImage: "folder") }
                .accessibilityIdentifier("fromFiles")
                .disabled(session.isImporting || current.remainingCapacity == 0)
            if session.isImporting { ProgressView("Importing photos…") }
            Text("\(current.assets.count) photos added")
                .accessibilityFocused($resultFocused)
                .accessibilityIdentifier("importResult")
            if !current.items.isEmpty {
                Text("\(current.items.filter { $0.failure != nil }.count) photos need attention")
            }
            ForEach(current.items) { item in
                VStack(alignment: .leading, spacing: 8) {
                    Label {
                        Text(verbatim: item.displayName).lineLimit(2)
                            .accessibilityLabel(Text(verbatim: item.displayName))
                    } icon: { Image(systemName: item.asset != nil ? "checkmark.circle" : "exclamationmark.triangle") }
                    if let failure = item.failure {
                        Text(failure.message)
                        Button("Select again to retry") { retryID = item.id; picker = item.source }
                            .accessibilityIdentifier("retry.\(item.id)")
                            .disabled(session.isImporting)
                    } else if item.asset == nil { Text("Waiting for import…") }
                    Button(role: .destructive) {
                        Task { await session.remove(item.id, draftID: draft.id) }
                    } label: { Label("Remove photo", systemImage: "trash") }
                    .disabled(session.isImporting)
                }
                .padding(.vertical, 4)
            }
        }
        .buttonStyle(.bordered)
    }

    private var toolButtons: some View {
        ForEach(EditorTool.allCases) { tool in
            Button {
                session.selectedTool = tool
            } label: {
                VStack(spacing: 6) {
                    Image(systemName: tool.symbol).accessibilityHidden(true)
                    Text(tool.title)
                    if session.selectedTool == tool {
                        Image(systemName: "checkmark").accessibilityHidden(true)
                    }
                }
                .frame(minWidth: 64, minHeight: 60)
                .padding(4)
            }
            .buttonStyle(.bordered)
            .tint(session.selectedTool == tool ? Color("AccentColor") : .secondary)
            .accessibilityLabel(Text(tool.title))
            .accessibilityAddTraits(session.selectedTool == tool ? .isSelected : [])
            .accessibilityIdentifier("tool.\(tool.rawValue)")
        }
    }
}

private extension EditorTool {
    var title: LocalizedStringKey {
        switch self {
        case .layout: "Layout"
        case .photos: "Photos"
        case .style: "Style"
        }
    }
}

#Preview("Narrow · German · accessibility · dark", traits: .fixedLayout(width: 375, height: 667)) {
    NavigationStack {
        EditorView(session: DraftSession(), draft: previewDraft)
    }
    .environment(\.locale, Locale(identifier: "de"))
    .environment(\.dynamicTypeSize, .accessibility1)
    .preferredColorScheme(.dark)
}

#Preview("Wide inspector", traits: .fixedLayout(width: 1194, height: 834)) {
    NavigationStack { EditorView(session: DraftSession(), draft: previewDraft) }
}

#Preview("Wide collapsed", traits: .fixedLayout(width: 1194, height: 834)) {
    NavigationStack {
        EditorView(session: DraftSession(), draft: previewDraft, inspectorExpanded: false)
    }
}

private let previewDraft = CollageDraft(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!)

private extension ImportFailure {
    var message: LocalizedStringKey {
        switch self {
        case .unavailable: "The source is unavailable. Reconnect the drive or make the photo available, then select it again."
        case .invalidImage: "This image is empty, damaged or unsupported. Choose a JPEG, HEIC or PNG."
        case .storage: "The photo could not be saved. Check available storage and try again."
        case .interrupted: "Import was interrupted. Select the photo again to retry."
        }
    }
}

struct AssetThumbnail: View {
    let url: URL
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFit() }
            else { Image(systemName: "photo").accessibilityLabel("Preview unavailable") }
        }
        .task(id: url) {
            let data = await Task.detached(priority: .utility) { try? Data(contentsOf: url) }.value
            image = data.flatMap(UIImage.init(data:))
        }
    }
}

private struct OriginalPhoto: View {
    let url: URL
    @State private var image: UIImage?
    @State private var failed = false
    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFit().accessibilityIdentifier("originalPhoto") }
            else if failed { Text("The photo could not be opened. Close and select it again to retry.").padding() }
            else { ProgressView("Opening photo…") }
        }
        .task(id: url) {
            let data = await Task.detached(priority: .utility) { try? Data(contentsOf: url) }.value
            image = data.flatMap(UIImage.init(data:))
            failed = image == nil
        }
    }
}

#if DEBUG
#Preview("Partial import · German · large text", traits: .fixedLayout(width: 744, height: 1133)) {
    partialImportPreview()
        .environment(\.locale, Locale(identifier: "de"))
        .environment(\.dynamicTypeSize, .accessibility1)
}

@MainActor private func partialImportPreview() -> some View {
    let root = URL.temporaryDirectory.appending(path: "TravelFramesPreview-\(UUID().uuidString)")
    let session = DraftSession(store: DraftStore(root: root))
    let draftID = UUID()
    let first = UUID()
    let duplicate = UUID()
    let draft = CollageDraft(id: draftID, items: [
        ImportItem(id: first, displayName: "IMG_0001.JPG", source: .photos,
                   asset: PhotoAsset(id: first, original: "originals/\(first)", pixelWidth: 120, pixelHeight: 80, orientation: 6)),
        ImportItem(id: UUID(), displayName: "Sehr langer deutscher Dateiname einer fehlgeschlagenen Reiseaufnahme.png", source: .files, failure: .unavailable),
        ImportItem(id: duplicate, displayName: "IMG_0001.JPG", source: .files,
                   asset: PhotoAsset(id: duplicate, original: "originals/\(duplicate)", pixelWidth: 80, pixelHeight: 120, orientation: 1))
    ])
    let folder = session.store.directory(draftID).appending(path: "thumbnails")
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let image = UIGraphicsImageRenderer(size: CGSize(width: 80, height: 120)).image { context in
        UIColor.systemOrange.setFill()
        context.fill(CGRect(x: 0, y: 0, width: 80, height: 120))
    }
    for id in [first, duplicate] { try? image.jpegData(compressionQuality: 0.8)?.write(to: session.store.thumbnailURL(id, draftID: draftID)) }
    session.open(draft)
    session.selectedTool = .photos
    return NavigationStack { EditorView(session: session, draft: draft) }
}

#endif
