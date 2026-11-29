import SwiftUI

struct EditorView: View {
    @Bindable var session: DraftSession
    let draft: CollageDraft
    private var current: CollageDraft { session.activeDraft ?? draft }
    @State private var exportController = makeExportController()
    @State private var showingExport = false
    @State private var showingAbout = false
    @AccessibilityFocusState private var aboutFocused: Bool
    @AccessibilityFocusState private var exportFocused: Bool
    @State private var showingPicker = false
    @State private var selectedID: UUID?
    @State private var swapSource: UUID?
    @State private var replacementID: UUID?
    @State private var pendingReplacementID: UUID?
    @Environment(\.scenePhase) private var scenePhase
    @State private var retryID: UUID?
    @State private var pendingSelections: [ImportSelection] = []
    @State private var pendingRetryID: UUID?
    @State private var inspecting: ImportItem?
    private enum InspectionFocus: Hashable { case selected, item(UUID) }
    @State private var inspectionOrigin: InspectionFocus?
    @AccessibilityFocusState private var inspectionFocus: InspectionFocus?
    @AccessibilityFocusState private var resultFocused: Bool
    @State private var inspectorExpanded = true
    @State private var hexInput = ""
    @State private var invalidHex = false
    @FocusState private var hexFocused: Bool
    @State private var colorSaveTask: Task<Void, Never>?
    @Environment(\.dynamicTypeSize) private var textSize

    init(session: DraftSession, draft: CollageDraft, inspectorExpanded: Bool = true, selectedID: UUID? = nil, swapSource: UUID? = nil) {
        self.session = session
        self.draft = draft
        _inspectorExpanded = State(initialValue: inspectorExpanded)
        _selectedID = State(initialValue: selectedID)
        _swapSource = State(initialValue: swapSource)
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
                ToolbarItem(placement: .topBarTrailing) {
                    Button { exportController.resetFeedback(); showingExport = true } label: {
                        Label("Save to Photos", systemImage: "square.and.arrow.down")
                    }
                    .accessibilityIdentifier("saveToPhotos")
                    .accessibilityFocused($exportFocused)
                    .disabled(current.renderComposition == nil || session.isImporting || exportController.state.busy)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingAbout = true } label: { Label("About TravelFrames", systemImage: "info.circle") }
                        .accessibilityIdentifier("aboutTravelFrames").accessibilityFocused($aboutFocused)
                }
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
        .sheet(isPresented: $showingAbout, onDismiss: { aboutFocused = true }) { AboutView() }
        .sheet(isPresented: $showingExport, onDismiss: { exportFocused = true }) {
            ExportPanel(controller: exportController, draft: current, store: session.store)
        }
        .sheet(isPresented: $showingPicker, onDismiss: pickerDismissed) {
            Group {
                #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("--ui-testing-import") {
                    DeterministicPicker(retrying: retryID != nil || replacementID != nil, fixtureIndex: current.assets.count, finished: picked)
                } else { nativePicker }
                #else
                nativePicker
                #endif
            }
        }
        .onChange(of: current.assets.map(\.id)) { _, ids in
            if let selectedID, !ids.contains(selectedID) { self.selectedID = ids.first }
            if let swapSource, !ids.contains(swapSource) { self.swapSource = nil }
        }
        .onChange(of: session.selectedTool) { _, _ in session.persistEdits() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { session.persistEdits() } }
        .onDisappear { colorSaveTask?.cancel(); session.persistEdits() }
        .sheet(item: $inspecting, onDismiss: { inspectionFocus = inspectionOrigin }) { item in
            NavigationStack {
                if let asset = item.asset {
                    OriginalPhoto(url: session.store.originalURL(asset, draftID: draft.id))
                        .navigationTitle(Text(verbatim: item.displayName))
                        .toolbar { Button("Close") { inspecting = nil } }
                }
            }
        }
    }

    private var nativePicker: some View {
        PhotoPicker(limit: retryID == nil && replacementID == nil ? current.remainingCapacity : 1, finished: picked)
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
                    if let composition = current.composition {
                        CollagePreview(composition: composition, draft: current, store: session.store,
                                       selectedID: selectedID, cropChanged: { id, crop, completed in
                            session.setCrop(crop, assetID: id, completed: completed)
                        }) { id in select(id) }
                        .disabled(session.isImporting)
                    } else if let item = current.items.first(where: { $0.asset != nil }) {
                        CollagePreview(composition: LayoutSuggestion(id: "single", name: "", ratio: current.ratio,
                            frames: [LayoutFrame(x: 0, y: 0, width: 1, height: 1)], assetIDs: [item.id], score: 0),
                            draft: current, store: session.store, selectedID: selectedID,
                            cropChanged: { id, crop, completed in session.setCrop(crop, assetID: id, completed: completed) },
                            inspect: { id in select(id) })
                    }
                }
            }
            .aspectRatio(current.ratio.aspect, contentMode: .fit)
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

    private var toolChooser: some View {
        Group {
            if textSize.isAccessibilitySize {
                toolPicker.pickerStyle(.menu)
            } else {
                toolPicker.pickerStyle(.segmented)
            }
        }
    }

    private var toolPicker: some View {
        Picker("Editing tools", selection: $session.selectedTool) {
            ForEach(EditorTool.allCases) { tool in
                Text(tool.title).tag(tool)
            }
        }
        .accessibilityIdentifier("editorTools")
        .accessibilityValue(Text(session.selectedTool.title))
    }

    private var toolPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !textSize.isAccessibilitySize { toolChooser.padding() }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if textSize.isAccessibilitySize { toolChooser }
                        Group {
                            switch session.selectedTool {
                            case .layout: SurfaceCard { layoutControls }
                            case .photos: SurfaceCard { photoControls }
                            case .style: SurfaceCard { styleControls }
                            }
                        }
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                    .padding()
                    .contentShape(Rectangle())
                    .id("toolPanelTop")
                }
                .onChange(of: session.selectedTool) { _, _ in proxy.scrollTo("toolPanelTop", anchor: .top) }
                .contentShape(Rectangle())
                .accessibilityIdentifier("toolPanel")
            }
        }
        .background(Color("Workspace"))
        .accessibilitySortPriority(1)
    }

    private var layoutControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Canvas format", selection: Binding(get: { current.ratio }, set: { ratio in
                Task { await session.chooseLayout(ratio: ratio, draftID: draft.id) }
            })) {
                ForEach(CanvasRatio.allCases) { ratio in Text(LocalizedStringKey(ratio.title)).tag(ratio) }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("canvasRatio")
            if current.assets.count < 2 {
                Text("Add at least two photos for layout suggestions.")
                Button { retryID = nil; replacementID = nil; session.selectedTool = .photos; showingPicker = true } label: { Label("Add photos", systemImage: "photo.badge.plus") }
                    .accessibilityIdentifier("layoutImport")
                    .disabled(session.isImporting || current.remainingCapacity == 0)
            } else {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(CollageLayout.suggestions(assets: current.assets, ratio: current.ratio)) { suggestion in
                            let selected = current.composition?.id == suggestion.id
                            // Preserve the saved assignment even when a new ratio reranks candidates.
                            let preview = selected ? (current.composition ?? suggestion) : suggestion
                            Button {
                                if !selected {
                                    Task { await session.chooseLayout(suggestion.id, draftID: draft.id) }
                                }
                            } label: {
                                VStack(spacing: 6) {
                                    CollagePreview(composition: preview, draft: current, store: session.store)
                                        .frame(width: 100, height: 100 / current.ratio.aspect)
                                        .overlay(Rectangle().stroke(selected ? Color.accentColor : .secondary, lineWidth: selected ? 3 : 1))
                                    Label {
                                        Text(LocalizedStringKey(suggestion.name))
                                            .fixedSize(horizontal: false, vertical: true)
                                    } icon: {
                                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    }
                                    .frame(width: 120, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(Text(LocalizedStringKey(suggestion.name)))
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .accessibilityIdentifier("layout.\(suggestion.id)")
                        }
                    }.padding(4)
                }
            }
        }
    }

    private func picked(_ selections: [ImportSelection]) {
        pendingSelections = selections
        pendingReplacementID = replacementID
        replacementID = nil
        pendingRetryID = retryID
        retryID = nil
        showingPicker = false
    }

    private func pickerDismissed() {
        let selections = pendingSelections
        let replacement = pendingReplacementID
        pendingReplacementID = nil
        replacementID = nil
        let target = pendingRetryID
        retryID = nil
        pendingSelections = []
        pendingRetryID = nil
        Task {
            if let replacement {
                let slot = current.composition?.assetIDs.firstIndex(of: replacement)
                await session.replace(selections, assetID: replacement, draftID: draft.id)
                if let slot, let ids = current.composition?.assetIDs, ids.indices.contains(slot) {
                    selectedID = ids[slot]
                } else if current.assets.count == 1 { selectedID = current.assets.first?.id }
            } else { await session.importSelections(selections, draftID: draft.id, retryID: target) }
            resultFocused = true
        }
    }

    private func select(_ id: UUID) {
        if let source = swapSource {
            swapSource = nil
            session.swap(source, id)
        }
        selectedID = id
        session.selectedTool = .photos
    }

    private func cropControls(_ asset: PhotoAsset) -> some View {
        let crop = current.crop(for: asset.id)
        return VStack(alignment: .leading, spacing: 12) {
            Text("Selected photo").font(.headline)
            Button("Open photo") { inspectionOrigin = .selected; inspecting = current.items.first { $0.id == asset.id } }
                .accessibilityFocused($inspectionFocus, equals: .selected)
                .accessibilityIdentifier("openSelectedPhoto")
            Button("Reset Crop") { session.resetCrop(assetID: asset.id) }
                .accessibilityIdentifier("resetCrop")
                .accessibilityHint(Text("Restores the suggested crop, or centers the photo while analysis is pending."))
            Slider(value: Binding(get: { current.crop(for: asset.id).zoom }, set: { value in
                var changed = current.crop(for: asset.id); changed.zoom = value; changed.manual = true
                session.setCrop(changed, assetID: asset.id, completed: false)
            }), in: 1...6, onEditingChanged: { editing in if !editing { session.persistEdits() } }) {
                Text("Zoom")
            } .accessibilityValue(Text(crop.zoom, format: .number.precision(.fractionLength(1))))
                .accessibilityIdentifier("cropZoom")
            Stepper("Zoom", value: Binding(get: { current.crop(for: asset.id).zoom }, set: { value in
                var changed = current.crop(for: asset.id); changed.zoom = value; changed.manual = true
                session.setCrop(changed, assetID: asset.id)
            }), in: 1...6, step: 0.25).accessibilityIdentifier("zoomStepper")
            ForEach(["Move photo left", "Move photo right", "Move photo up", "Move photo down"], id: \.self) { title in
                Button(LocalizedStringKey(title)) {
                    guard let frameSize = cropFrameSize(asset.id) else { return }
                    let dx = title == "Move photo left" ? -0.08 : title == "Move photo right" ? 0.08 : 0
                    let dy = title == "Move photo up" ? -0.08 : title == "Move photo down" ? 0.08 : 0
                    session.setCrop(crop.panned(translation: CGSize(width: dx * frameSize.width, height: dy * frameSize.height),
                        source: CGSize(width: asset.displayedWidth, height: asset.displayedHeight), frame: frameSize), assetID: asset.id)
                }.accessibilityIdentifier(title)
            }
            Text("Position: \(Int(crop.x * 100)), \(Int(crop.y * 100))")
                .accessibilityIdentifier("cropPosition")
            Button("Swap Photos") { swapSource = asset.id }.disabled(current.assets.count < 2)
                .accessibilityIdentifier("swapPhotos")
            if swapSource != nil {
                Button("Cancel swap") { swapSource = nil }.accessibilityIdentifier("cancelSwap")
                ForEach(Array((current.composition?.assetIDs ?? []).enumerated()), id: \.element) { index, id in
                    Button { select(id) } label: { Text("Photo \(index + 1) of \(current.assets.count)") }
                        .accessibilityIdentifier("swapTarget.\(index)")
                }
            }
            Button("Replace Photo") { replacementID = asset.id; showingPicker = true }
                .accessibilityIdentifier("replacePhoto")
        }.disabled(session.isImporting)
    }

    private func cropFrameSize(_ id: UUID) -> CGSize? {
        let size = CGSize(width: 1000, height: 1000 / current.ratio.aspect)
        guard let composition = current.composition else { return current.resolvedStyle.rect(LayoutFrame(x: 0, y: 0, width: 1, height: 1), in: size).size }
        guard let index = composition.assetIDs.firstIndex(of: id) else { return nil }
        return current.resolvedStyle.rect(composition.frames[index], in: size).size
    }

    private func styleSlider(_ title: String, key: WritableKeyPath<CollageStyle, Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading) {
            HStack(alignment: .firstTextBaseline) {
                Text(LocalizedStringKey(title)).foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text(current.resolvedStyle[keyPath: key] / 1000, format: .percent.precision(.fractionLength(1)))
                    .monospacedDigit().foregroundStyle(.secondary)
                    .accessibilityIdentifier("styleValue.\(title)")
            }
            Slider(value: Binding(get: { current.resolvedStyle[keyPath: key] }, set: { value in
                session.edit({ draft in var style = draft.resolvedStyle; style[keyPath: key] = value; draft.style = style }, completed: false)
            }), in: range, step: 1, onEditingChanged: { editing in if !editing { session.persistEdits() } }) {
                Text(LocalizedStringKey(title))
            }.accessibilityValue(Text(current.resolvedStyle[keyPath: key] / 1000, format: .percent.precision(.fractionLength(1))))
                .accessibilityIdentifier(title)
        }
    }

    private var effectiveRadius: Double {
        let size = CGSize(width: 1000, height: 1000 / current.ratio.aspect)
        return current.renderComposition?.cells.map { cell in
            current.resolvedStyle.cornerRadius(in: current.resolvedStyle.rect(cell.frame, in: size), canvas: size)
        }.min() ?? current.resolvedStyle.radius
    }

    private var styleControls: some View {
        VStack(alignment: .leading, spacing: 16) {
            styleSlider("Photo Spacing", key: \.spacing, range: CollageStyle.insetRange)
            styleSlider("Outer Margin", key: \.margin, range: CollageStyle.insetRange)
            styleSlider("Corner Radius", key: \.radius, range: 0...100)
            if effectiveRadius < current.resolvedStyle.radius {
                Text("Visible corner radius: \(effectiveRadius / 1000, format: .percent.precision(.fractionLength(1)))")
            }
            Text("Values are percentages of the canvas width.").font(.caption)
            Divider()
            ColorPicker("Canvas background", selection: backgroundColor, supportsOpacity: false)
                .foregroundStyle(.primary)
                .accessibilityIdentifier("canvasColorPicker")
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("HEX").font(.subheadline)
                TextField("#RRGGBB", text: $hexInput)
                    .font(.system(.subheadline, design: .monospaced))
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .keyboardType(.asciiCapable)
                    .submitLabel(.done)
                    .focused($hexFocused)
                    .accessibilityLabel("HEX color")
                    .accessibilityIdentifier("canvasHex")
                    .onSubmit { applyHex() }
                    .onChange(of: hexInput) { _, _ in invalidHex = false }
                Button("Apply") { applyHex() }
                    .accessibilityIdentifier("applyCanvasHex")
            }
            if invalidHex {
                Text("Enter six hexadecimal digits, for example #2F6BFF.")
                    .font(.caption).foregroundStyle(.red)
                    .accessibilityIdentifier("canvasHexError")
            }
            Menu {
                ForEach(CanvasBackground.allCases, id: \.self) { value in
                    Button { setBackground(value) } label: {
                        if current.resolvedStyle.background == value {
                            Label(LocalizedStringKey(value.title), systemImage: "checkmark")
                        } else { Text(LocalizedStringKey(value.title)) }
                    }
                }
            } label: {
                LabeledContent("Color presets") { Text(LocalizedStringKey(current.resolvedStyle.background.title)) }
            }
            .accessibilityIdentifier("canvasBackground")
            if session.hasUnsavedEdits { Button("Save changes") { session.persistEdits() } }
        }
        .onAppear { hexInput = current.resolvedStyle.background.hex }
        .onChange(of: current.resolvedStyle.background) { _, value in
            if !hexFocused { hexInput = value.hex; invalidHex = false }
        }
    }

    private var backgroundColor: Binding<Color> {
        Binding(get: {
            let rgb = current.resolvedStyle.background.rgb
            return Color(.sRGB, red: rgb.0, green: rgb.1, blue: rgb.2, opacity: 1)
        }, set: { color in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let rgb = UIColor(color).cgColor.converted(to: space, intent: .relativeColorimetric, options: nil)?.components,
                  rgb.count >= 3 else { return }
            let value = CanvasBackground(red: rgb[0], green: rgb[1], blue: rgb[2])
            if value.hex != current.resolvedStyle.background.hex { setBackground(value, debounce: true) }
        })
    }

    private func setBackground(_ value: CanvasBackground, debounce: Bool = false) {
        colorSaveTask?.cancel()
        session.edit({ draft in var style = draft.resolvedStyle; style.background = value; draft.style = style }, completed: !debounce)
        hexInput = value.hex
        invalidHex = false
        if debounce {
            colorSaveTask = Task {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                session.persistEdits()
            }
        }
    }

    private func applyHex() {
        guard let value = CanvasBackground(hex: hexInput) else { invalidHex = true; return }
        if value.hex != current.resolvedStyle.background.hex { setBackground(value) }
        hexInput = current.resolvedStyle.background.hex
        invalidHex = false
        hexFocused = false
    }

    private var photoControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(current.remainingCapacity) photo slots remaining")
            Button { retryID = nil; showingPicker = true } label: { Label("Add Photos", systemImage: "photo.on.rectangle") }
                .accessibilityIdentifier("fromPhotos")
                .disabled(session.isImporting || current.remainingCapacity == 0)
            ProgressView("Importing photos…").opacity(session.isImporting ? 1 : 0)
                .accessibilityHidden(!session.isImporting)
            Text("\(current.assets.count) photos added")
                .accessibilityFocused($resultFocused)
                .accessibilityIdentifier("importResult")
            if !current.items.isEmpty {
                Text("\(current.items.filter { $0.failure != nil }.count) photos need attention")
            }
            if let selectedID, let asset = current.assets.first(where: { $0.id == selectedID }) {
                cropControls(asset)
            }
            if session.hasUnsavedEdits {
                Text("Crop, assignments and style changes are unsaved. Try saving again.")
                Button("Save changes") { session.persistEdits() }
            }
            ForEach(current.items) { item in
                VStack(alignment: .leading, spacing: 8) {
                    Label {
                        Text(verbatim: item.displayName).lineLimit(2)
                            .accessibilityLabel(Text(verbatim: item.displayName))
                    } icon: { Image(systemName: item.asset != nil ? "checkmark.circle" : "exclamationmark.triangle") }
                    if item.asset != nil {
                        Button { inspectionOrigin = .item(item.id); inspecting = item } label: { Text("Open photo") }
                            .accessibilityFocused($inspectionFocus, equals: .item(item.id))
                    }
                    if let failure = item.failure {
                        Text(failure.message)
                        Button("Select again to retry") { retryID = item.id; showingPicker = true }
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
        case .unavailable: "The photo is unavailable offline. Make it available in Photos, then select it again."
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
            image = nil
            #if DEBUG
            let draftID = url.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
            if ProcessInfo.processInfo.arguments.contains("--ui-testing-delay-thumbnail=\(draftID)") {
                await ThumbnailTestGate.shared.wait()
            }
            #endif
            let data = await Task.detached(priority: .utility) { try? Data(contentsOf: url) }.value
            guard !Task.isCancelled else { return }
            image = data.flatMap(UIImage.init(data:))
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--ui-testing-delay-thumbnail=\(draftID)") {
                ThumbnailTestGate.shared.loaded = image != nil
            }
            #endif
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

/// One drawing path for suggestions and canvas. Upright previews are clipped once.
struct CollagePreview: View {
    let composition: LayoutSuggestion
    let draft: CollageDraft
    let store: DraftStore
    var selectedID: UUID? = nil
    var cropChanged: ((UUID, PhotoCrop, Bool) -> Void)? = nil
    var inspect: ((UUID) -> Void)? = nil
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                let rgb = draft.resolvedStyle.background.rgb
                Color(.sRGB, red: rgb.0, green: rgb.1, blue: rgb.2, opacity: 1)
                ForEach(Array(composition.assetIDs.enumerated()), id: \.element) { index, id in
                    let rect = draft.resolvedStyle.rect(composition.frames[index], in: geometry.size)
                    let radius = draft.resolvedStyle.cornerRadius(in: rect, canvas: geometry.size)
                    Group {
                        if let inspect {
                            CropFrame(selected: selectedID == id, crop: draft.crop(for: id),
                                source: draft.assets.first(where: { $0.id == id }).map { CGSize(width: $0.displayedWidth, height: $0.displayedHeight) } ?? .zero,
                                size: rect.size, changed: { crop, completed in cropChanged?(id, crop, completed) },
                                select: { inspect(id) }) { photo(id, size: rect.size) }
                                .accessibilityLabel(Text("Photo \(index + 1) of \(composition.assetIDs.count)"))
                                .accessibilityValue(Text(verbatim: id.uuidString))
                                .accessibilityIdentifier("asset.\(id)")
                        } else { photo(id, size: rect.size).accessibilityHidden(true) }
                    }
                    .frame(width: rect.width, height: rect.height)
                    .clipShape(RoundedRectangle(cornerRadius: radius))
                    .overlay {
                        if selectedID == id {
                            RoundedRectangle(cornerRadius: radius).strokeBorder(Color.accentColor, lineWidth: 3)
                                .overlay(alignment: .topTrailing) { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor).padding(4) }
                                .allowsHitTesting(false).accessibilityHidden(true)
                        }
                    }
                    .offset(x: rect.minX, y: rect.minY)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .clipped()
        }
    }
    private func photo(_ id: UUID, size: CGSize) -> some View {
        LayoutPhoto(store: store, draftID: draft.id, asset: draft.assets.first { $0.id == id }, size: size, maxPixels: inspect == nil ? 480 : 1440, crop: draft.crop(for: id))
    }
}

private struct LayoutPhoto: View {
    let store: DraftStore
    let draftID: UUID
    let asset: PhotoAsset?
    let size: CGSize
    let maxPixels: Int
    var crop = PhotoCrop()
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image, let asset, let rect = crop.visibleRect(
                source: CGSize(width: asset.displayedWidth, height: asset.displayedHeight), frame: size) {
                let scale = size.width / rect.width
                Image(uiImage: image).resizable()
                    .frame(width: Double(asset.displayedWidth) * scale, height: Double(asset.displayedHeight) * scale)
                    .offset(x: (Double(asset.displayedWidth) / 2 - rect.midX) * scale,
                            y: (Double(asset.displayedHeight) / 2 - rect.midY) * scale)
            }
            else { Color("Canvas").overlay(Image(systemName: "photo").accessibilityLabel("Preview unavailable")) }
        }
        .frame(width: size.width, height: size.height).clipped()
        .task(id: asset?.id) {
            guard let asset else { return }
            let loaded = await LayoutImageCache.shared.image(store: store, draftID: draftID, asset: asset, maxPixels: maxPixels)
            guard !Task.isCancelled else { return }
            image = loaded
        }
    }
}

/// Bounded decoded upright previews; the actor store regenerates a purged disk cache.
@MainActor private final class LayoutImageCache {
    static let shared = LayoutImageCache()
    private let cache = NSCache<NSString, UIImage>()
    init() { cache.totalCostLimit = 24 * 1024 * 1024 }
    func image(store: DraftStore, draftID: UUID, asset: PhotoAsset, maxPixels: Int) async -> UIImage? {
        let url = store.thumbnailURL(asset.id, draftID: draftID)
        let key = "\(url.path)-\(maxPixels)" as NSString
        if let image = cache.object(forKey: key) { return image }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-testing-delay-thumbnail=\(draftID.uuidString)") {
            await ThumbnailTestGate.shared.wait()
            guard !Task.isCancelled else { return nil }
        }
        #endif
        guard let data = await store.previewData(asset, draftID: draftID, maxPixels: maxPixels), let image = UIImage(data: data) else { return nil }
        cache.setObject(image, forKey: key, cost: Int(image.size.width * image.size.height * 4))
        return image
    }
}

#if DEBUG
#Preview("Two portraits · light", traits: .fixedLayout(width: 375, height: 667)) {
    layoutFixturePreview(count: 2, ratio: .portrait).preferredColorScheme(.light)
}
#Preview("Harbor and details · dark", traits: .fixedLayout(width: 744, height: 1133)) {
    layoutFixturePreview(count: 3, ratio: .portrait).preferredColorScheme(.dark)
}
#Preview("Six mixed · narrow mini · German story", traits: .fixedLayout(width: 500, height: 900)) {
    layoutFixturePreview(count: 6, ratio: .story).environment(\.locale, Locale(identifier: "de"))
}

#Preview("Smart Crop · before") { layoutFixturePreview(count: 2, ratio: .square, smartPhase: 0) }
#Preview("Smart Crop · suggested") { layoutFixturePreview(count: 2, ratio: .square, smartPhase: 1) }
#Preview("Smart Crop · manual override") { layoutFixturePreview(count: 2, ratio: .square, smartPhase: 2) }

/// Neutral local fixtures with stable identities and visible circles/seams.
@MainActor private func layoutFixturePreview(count: Int, ratio: CanvasRatio, smartPhase: Int? = nil) -> some View {
    let draftID = UUID(uuidString: "00000000-0000-0000-0000-000000000030")!
    let store = DraftStore(root: URL.temporaryDirectory.appending(path: "TravelFramesLayoutPreviews/\(count)"))
    let session = DraftSession(store: store, analyzer: nil)
    var draft = CollageDraft(id: draftID)
    draft.canvasRatio = ratio
    try? FileManager.default.createDirectory(at: store.directory(draftID).appending(path: "thumbnails"), withIntermediateDirectories: true)
    for index in 0..<count {
        let id = UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index + 101))!
        let sizes = count == 2 ? [CGSize(width: 160, height: 240)] : [CGSize(width: 320, height: 160), CGSize(width: 160, height: 240), CGSize(width: 200, height: 200)]
        let size = smartPhase == nil ? sizes[index % sizes.count] : CGSize(width: 400, height: 300)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            let cg = context.cgContext
            UIColor(white: 0.25 + Double(index) * 0.1, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor.white.setStroke(); cg.setLineWidth(4)
            cg.strokeEllipse(in: CGRect(x: size.width / 2 - 35, y: size.height / 2 - 35, width: 70, height: 70))
            UIColor.systemOrange.setFill()
            context.fill(CGRect(x: 8, y: 8, width: 12, height: size.height - 16))
            if smartPhase != nil {
                // Anonymous drawn portrait; no third-party face image in app previews.
                let head = CGRect(x: size.width * 0.7, y: size.height * 0.12, width: size.width * 0.2, height: size.height * 0.24)
                UIColor.white.setFill(); cg.fillEllipse(in: head)
                UIColor.black.setFill()
                cg.fillEllipse(in: CGRect(x: head.minX + 18, y: head.minY + 22, width: 6, height: 6))
                cg.fillEllipse(in: CGRect(x: head.maxX - 24, y: head.minY + 22, width: 6, height: 6))
            }
            (String(UnicodeScalar(65 + index)!) as NSString).draw(at: CGPoint(x: 28, y: 12), withAttributes: [.font: UIFont.systemFont(ofSize: 28), .foregroundColor: UIColor.white])
        }
        try? image.jpegData(compressionQuality: 0.9)?.write(to: store.thumbnailURL(id, draftID: draftID))
        let asset = PhotoAsset(id: id, original: "originals/\(id)", pixelWidth: Int(size.width), pixelHeight: Int(size.height), orientation: 1)
        draft.items.append(ImportItem(id: id, displayName: "Fixture \(index + 1)", source: .files, asset: asset))
    }
    draft.reconcileLayout()
    if count == 3 {
        draft.style = CollageStyle(spacing: 24, margin: 35, radius: 60, background: .ocean)
        if let id = draft.assets.dropFirst().first?.id { draft.crops?[id] = PhotoCrop(x: 0.65, y: 0.6, zoom: 2, manual: true) }
    }
    if let smartPhase, smartPhase > 0, let cells = draft.renderComposition?.cells {
        for cell in cells {
            let size = draft.resolvedStyle.rect(cell.frame, in: CGSize(width: 1000, height: 1000 / ratio.aspect)).size
            let subject = CropSubject(bounds: CGRect(x: 0.7, y: 0.12, width: 0.2, height: 0.24))
            var crop = subject.crop(source: CGSize(width: cell.asset.displayedWidth, height: cell.asset.displayedHeight), frame: size)
            crop.analysisPending = false; crop.smartX = crop.x; crop.smartY = crop.y
            if smartPhase == 2 { crop.x = 0.4; crop.zoom = 2; crop.manual = true }
            draft.crops?[cell.asset.id] = crop
        }
    }
    session.open(draft)
    session.selectedTool = count == 6 || smartPhase != nil ? .photos : .style
    let selected = count == 3 ? draft.assets.dropFirst().first?.id : draft.assets.first?.id
    return NavigationStack {
        EditorView(session: session, draft: draft, selectedID: selected, swapSource: count == 6 ? selected : nil)
    }
}
#endif

/// Capture gesture starts once: SwiftUI translations and magnification are totals.
private struct CropFrame<Content: View>: View {
    let selected: Bool
    let crop: PhotoCrop
    let source: CGSize
    let size: CGSize
    let changed: (PhotoCrop, Bool) -> Void
    let select: () -> Void
    @ViewBuilder let content: () -> Content
    @State private var dragStart: PhotoCrop?
    @State private var zoomStart: PhotoCrop?
    var body: some View {
        Button(action: select) { content().contentShape(Rectangle()) }.buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .simultaneousGesture(DragGesture().onChanged { value in
                guard selected else { return }
                if dragStart == nil { dragStart = crop }
                changed((dragStart ?? crop).panned(translation: value.translation, source: source, frame: size), false)
            }.onEnded { value in
                if let start = dragStart { changed(start.panned(translation: value.translation, source: source, frame: size), true) }
                dragStart = nil
            }, including: selected ? .all : .subviews)
            .simultaneousGesture(MagnifyGesture().onChanged { value in
                guard selected else { return }
                if zoomStart == nil { zoomStart = crop }
                var updated = zoomStart ?? crop; updated.zoom *= value.magnification; updated.manual = true
                changed(updated.clamped(source: source, frame: size), false)
            }.onEnded { value in
                if var updated = zoomStart {
                    updated.zoom *= value.magnification; updated.manual = true
                    changed(updated.clamped(source: source, frame: size), true)
                }
                zoomStart = nil
            }, including: selected ? .all : .subviews)
    }
}

@MainActor private func makeExportController() -> ExportController {
    #if DEBUG
    let arguments = ProcessInfo.processInfo.arguments
    if arguments.contains("--ui-testing"),
       let flag = arguments.first(where: { $0.hasPrefix("--ui-testing-export=") }),
       let outcome = FixturePhotosWriter.Outcome(rawValue: String(flag.dropFirst("--ui-testing-export=".count))) {
        return ExportController(writer: FixturePhotosWriter(outcome))
    }
    #endif
    return ExportController()
}

struct ExportPanel: View {
    @Bindable var controller: ExportController
    let draft: CollageDraft
    let store: DraftStore
    @State private var format: ExportFormat = .jpeg
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var contentHeight: CGFloat = 0
    @State private var headerHeight: CGFloat = 0
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Save to Photos").font(.headline)
                Spacer(minLength: 8)
                Button(controller.state == .ready ? "Cancel" : "Close") { dismiss() }
                    .buttonStyle(.glass).disabled(controller.state.busy)
            }
            .padding(16)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("Image format", selection: $format) {
                        ForEach(ExportFormat.allCases, id: \.self) { value in Text(verbatim: value.title).tag(value) }
                    }.pickerStyle(.segmented).accessibilityIdentifier("exportFormat")
                        .disabled(controller.state.busy || controller.state == .saved)
                    Text(dimensions).font(.subheadline).foregroundStyle(.secondary)
                    Group {
                        if controller.state.busy {
                            ProgressView(stage).accessibilityIdentifier("exportProgress")
                        } else if controller.state == .saved {
                            Label("Collage saved to Photos.", systemImage: "checkmark.circle").accessibilityIdentifier("exportSaved")
                        } else if case .failed(let failure) = controller.state {
                            Text(failure.message).accessibilityIdentifier("exportFailure")
                        } else {
                            Text("Save one finished image to your photo library.").foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                    if case .failed(let failure) = controller.state, failure == .denied, let url = URL(string: UIApplication.openSettingsURLString) {
                        Button("Open Settings") { openURL(url) }
                    }
                    if case .failed = controller.state {
                        Button("Try Again") { save() }.accessibilityIdentifier("exportRetry").buttonStyle(.glassProminent)
                    } else {
                        Button("Save to Photos") { save() }.accessibilityIdentifier("exportConfirm")
                            .buttonStyle(.glassProminent).disabled(controller.state.busy || controller.state == .saved)
                    }
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color("ToolSurface"))
        .frame(idealHeight: contentHeight > 0 ? contentHeight + headerHeight : nil)
        .presentationSizing(.form.fitted(horizontal: false, vertical: true))
        .presentationDetents([.height(max(260, contentHeight + headerHeight))])
        .interactiveDismissDisabled(controller.state.busy)
        .onAppear { format = controller.lastFormat }
    }
    private var dimensions: String {
        let size = draft.ratio.exportSize
        return String(localized: "\(Int(size.width)) × \(Int(size.height)) pixels")
    }
    private var stage: LocalizedStringKey {
        switch controller.state {
        case .authorizing: "Checking Photos access…"
        case .rendering: "Rendering collage…"
        default: "Saving to Photos…"
        }
    }
    private func save() {
        guard let composition = draft.renderComposition else { return }
        controller.save(composition, store: store, format: format)
    }
}

#if DEBUG
#Preview("Export · ready") { exportPreview(nil) }
#Preview("Export · saving") { exportPreview(.progress) }
#Preview("Export · denied · German large text") {
    exportPreview(.denied).environment(\.locale, Locale(identifier: "de")).environment(\.dynamicTypeSize, .accessibility1)
}
#Preview("Export · failed") { exportPreview(.failed) }
#Preview("Export · confirmed") { exportPreview(.saved) }

@MainActor private func exportPreview(_ outcome: FixturePhotosWriter.Outcome?) -> some View {
    let root = URL.temporaryDirectory.appending(path: "TravelFramesExportPreview-\(UUID().uuidString)")
    let store = DraftStore(root: root)
    let id = UUID(), assetID = UUID()
    let original = "originals/\(assetID.uuidString)"
    try? FileManager.default.createDirectory(at: store.directory(id).appending(path: "originals"), withIntermediateDirectories: true)
    let image = UIGraphicsImageRenderer(size: CGSize(width: 120, height: 80)).image { context in
        UIColor.systemOrange.setFill(); context.fill(CGRect(x: 0, y: 0, width: 120, height: 80))
    }
    let asset = PhotoAsset(id: assetID, original: original, pixelWidth: 120, pixelHeight: 80, orientation: 1)
    try? image.pngData()?.write(to: store.originalURL(asset, draftID: id))
    let draft = CollageDraft(id: id, items: [ImportItem(id: assetID, displayName: "Preview", source: .files, asset: asset)])
    let controller = ExportController(writer: FixturePhotosWriter(outcome ?? .saved))
    return ExportPanel(controller: controller, draft: draft, store: store)
        .task {
            if outcome != nil, let composition = draft.renderComposition {
                await controller.save(composition, store: store, format: .jpeg)?.value
            }
        }
}
#endif
