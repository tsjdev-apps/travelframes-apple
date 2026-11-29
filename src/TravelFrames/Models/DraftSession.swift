import Foundation
import Observation

enum EditorTool: String, CaseIterable, Identifiable {
    case layout, photos, style
    var id: Self { self }
    var symbol: String {
        switch self {
        case .layout: "rectangle.split.2x2"
        case .photos: "photo.on.rectangle"
        case .style: "paintpalette"
        }
    }
}

@MainActor @Observable
final class DraftSession {
    private(set) var activeDraft: CollageDraft?
    private(set) var recentDrafts: [CollageDraft] = []
    private(set) var isImporting = false
    var selectedTool: EditorTool = .layout
    var errorMessage: String?
    let store: DraftStore
    private let makeID: () -> UUID
    private var saveTask: Task<Void, Never>?
    private var saveRevisions: [UUID: Int] = [:]
    private var unsavedIDs: Set<UUID> = []
    var hasUnsavedEdits: Bool { activeDraft.map { unsavedIDs.contains($0.id) } ?? false }
    private let analyzer: (any CropAnalyzing)?
    private(set) var analysisTask: Task<Void, Never>?
    private var analysisGeneration = UUID()
    private var subjects: [UUID: CropSubject] = [:]
    private var activeCropEdits: Set<UUID> = []
    private var loaded = false
    private var creating = false
    private var deletedIDs: Set<UUID> = []

    init(store: DraftStore = DraftStore(root: DraftStore.applicationRoot), makeID: @escaping () -> UUID = UUID.init, analyzer: (any CropAnalyzing)? = VisionCropAnalyzer.shared) {
        self.analyzer = analyzer
        self.store = store
        self.makeID = makeID
    }

    func refresh() async {
        do {
            let saved = try await store.loadAll()
            let unsaved = recentDrafts.filter { unsavedIDs.contains($0.id) }
            recentDrafts = (unsaved + saved.filter { !unsavedIDs.contains($0.id) }).sorted { $0.updatedAt > $1.updatedAt }
            loaded = true
        }
        catch { errorMessage = String(localized: "Draft storage is unavailable. Try again.") }
    }

    func loadIfNeeded() async { if !loaded { await refresh() } }

    func createDraft() async {
        guard activeDraft == nil, !creating else { return }
        creating = true
        defer { creating = false }
        do {
            let draft = try await store.create(makeID())
            selectedTool = .layout
            update(draft)
            activeDraft = draft
        } catch { errorMessage = String(localized: "Draft storage is unavailable. Try again.") }
    }

    func open(_ draft: CollageDraft) {
        cancelAnalysis()
        subjects = [:]
        activeCropEdits = []
        selectedTool = .layout
        activeDraft = draft
        startAnalysis()
    }
    func closeDraft() {
        cancelAnalysis()
        subjects = [:]
        activeCropEdits = []
        persistEdits()
        activeDraft = nil
    }

    func edit(_ change: (inout CollageDraft) -> Void, completed: Bool = true) {
        guard var draft = activeDraft, !isImporting else { return }
        change(&draft)
        draft.reconcileLayout()
        remapDefaults(&draft)
        draft.updatedAt = Date()
        update(draft)
        unsavedIDs.insert(draft.id)
        saveRevisions[draft.id, default: 0] += 1
        if completed { persistEdits() }
    }

    func persistEdits() {
        guard hasUnsavedEdits, let snapshot = activeDraft else { return }
        let previous = saveTask
        let revision = saveRevisions[snapshot.id, default: 0]
        saveTask = Task {
            await previous?.value
            do {
                try await store.setEdits(snapshot)
                if revision == saveRevisions[snapshot.id] { unsavedIDs.remove(snapshot.id) }
            } catch {
                errorMessage = String(localized: "Crop, assignments and style changes are unsaved. Try saving again.")
            }
        }
    }

    func flushEdits() async { persistEdits(); await saveTask?.value }

    func setCrop(_ crop: PhotoCrop, assetID: UUID, completed: Bool = true) {
        if completed { activeCropEdits.remove(assetID) } else { activeCropEdits.insert(assetID) }
        edit({ draft in
            var owned = crop
            let previous = draft.crop(for: assetID)
            owned.manual = true
            owned.analysisPending = previous.analysisPending
            owned.smartX = previous.smartX
            owned.smartY = previous.smartY
            if draft.crops == nil { draft.crops = [:] }
            draft.crops?[assetID] = owned
        }, completed: completed)
    }

    func resetCrop(assetID: UUID) {
        activeCropEdits.remove(assetID)
        edit { draft in
            let previous = draft.crop(for: assetID)
            var crop = PhotoCrop(x: previous.smartX ?? 0.5, y: previous.smartY ?? 0.5)
            crop.analysisPending = previous.analysisPending
            crop.smartX = previous.smartX
            crop.smartY = previous.smartY
            draft.crops?[assetID] = crop
        }
        startAnalysis()
    }

    private func cancelAnalysis() {
        analysisGeneration = UUID()
        analysisTask?.cancel()
        analysisTask = nil
    }

    private func remapDefaults(_ draft: inout CollageDraft) {
        guard let composition = draft.renderComposition else { return }
        for cell in composition.cells {
            let id = cell.asset.id
            guard let subject = subjects[id], !activeCropEdits.contains(id) else { continue }
            let frame = draft.resolvedStyle.rect(cell.frame, in: CGSize(width: 1000, height: 1000 / draft.ratio.aspect)).size
            var proposed = subject.crop(source: CGSize(width: cell.asset.displayedWidth, height: cell.asset.displayedHeight), frame: frame)
            proposed.analysisPending = false
            proposed.smartX = proposed.x; proposed.smartY = proposed.y
            if !draft.crop(for: id).manual { draft.crops?[id] = proposed }
        }
    }

    private func startAnalysis() {
        guard let analyzer, analysisTask == nil, !isImporting, let draftID = activeDraft?.id else { return }
        let generation = analysisGeneration
        analysisTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled, generation == analysisGeneration,
                  let draft = activeDraft, draft.id == draftID,
                  let asset = draft.assets.first(where: { draft.crop(for: $0.id).analysisPending && !draft.crop(for: $0.id).manual }) {
                let subject = try? await analyzer.subject(at: store.originalURL(asset, draftID: draftID))
                guard !Task.isCancelled, generation == analysisGeneration,
                      let current = activeDraft, current.id == draftID,
                      current.assets.contains(asset), !isImporting else { break }
                // Evidence follows the asset, geometry is resolved only at commit.
                if let subject { subjects[asset.id] = subject }
                if !current.crop(for: asset.id).manual && !activeCropEdits.contains(asset.id) {
                    edit { changed in
                        var crop = changed.crop(for: asset.id)
                        crop.analysisPending = false
                        crop.smartX = 0.5; crop.smartY = 0.5
                        changed.crops?[asset.id] = crop
                    }
                }
            }
            if generation == analysisGeneration { analysisTask = nil }
        }
    }

    /// Also lets deterministic tests await commit, without timing sleeps.
    func finishAnalysis() async { await analysisTask?.value }

    func swap(_ first: UUID, _ second: UUID) {
        guard first != second else { return }
        edit { draft in
            guard var layout = draft.composition?.selection,
                  let a = layout.assetIDs.firstIndex(of: first), let b = layout.assetIDs.firstIndex(of: second) else { return }
            layout.assetIDs.swapAt(a, b)
            draft.layout = layout
        }
    }

    func replace(_ selections: [ImportSelection], assetID: UUID, draftID: UUID) async {
        guard !selections.isEmpty, !isImporting else { return }
        guard selections.count == 1 else {
            errorMessage = String(localized: "To replace a photo, select one image."); return
        }
        cancelAnalysis()
        defer { startAnalysis() }
        await flushEdits()
        guard !hasUnsavedEdits else { return }
        isImporting = true
        defer { isImporting = false }
        do {
            let selection = selections[0]
            let representation = try await selection.load()
            defer { if representation.temporary { try? FileManager.default.removeItem(at: representation.url) } }
            update(try await store.importFile(representation.url, itemID: assetID, draftID: draftID,
                                              replacement: (selection.displayName, selection.source)))
        } catch {
            errorMessage = String(localized: "Replacement failed. The previous photo and crop are unchanged. Select an available JPEG, HEIC or PNG and try again.")
        }
    }

    private func update(_ draft: CollageDraft) {
        guard !deletedIDs.contains(draft.id) else { return }
        if activeDraft?.id == draft.id {
            let currentIDs = Set(draft.assets.map(\.id))
            subjects = subjects.filter { currentIDs.contains($0.key) }
            activeCropEdits.formIntersection(currentIDs)
            activeDraft = draft
        }
        recentDrafts.removeAll { $0.id == draft.id }
        recentDrafts.insert(draft, at: 0)
    }

    func delete(_ id: UUID) async {
        if activeDraft?.id == id {
            cancelAnalysis()
            await flushEdits()
        }
        defer { startAnalysis() }
        do {
            try await store.delete(id)
            deletedIDs.insert(id)
            recentDrafts.removeAll { $0.id == id }
            if activeDraft?.id == id { closeDraft() }
        } catch { errorMessage = String(localized: "Draft storage is unavailable. Try again.") }
    }

    func chooseLayout(_ templateID: String? = nil, ratio: CanvasRatio? = nil, draftID: UUID) async {
        guard !isImporting, activeDraft?.id == draftID else { return }
        edit { draft in
            if let ratio { draft.canvasRatio = ratio }
            if let templateID, let suggestion = CollageLayout.suggestions(assets: draft.assets, ratio: draft.ratio).first(where: { $0.id == templateID }) {
                draft.layout = suggestion.selection
            }
        }
        await flushEdits()
    }

    func remove(_ itemID: UUID, draftID: UUID) async {
        cancelAnalysis()
        defer { startAnalysis() }
        await flushEdits()
        guard !hasUnsavedEdits else { return }
        do { update(try await store.removeItem(itemID, draftID: draftID)) }
        catch { errorMessage = String(localized: "Draft storage is unavailable. Try again.") }
    }

    func importSelections(_ selections: [ImportSelection], draftID: UUID, retryID: UUID? = nil) async {
        guard !isImporting, !selections.isEmpty else { return }
        guard let draft = recentDrafts.first(where: { $0.id == draftID }) else { return }
        guard selections.count <= (retryID == nil ? draft.remainingCapacity : 1) else {
            errorMessage = retryID == nil
                ? String(localized: "Too many photos. Select only the remaining capacity shown in the editor.")
                : String(localized: "To retry a photo, select one replacement.")
            return
        }
        cancelAnalysis()
        defer { startAnalysis() }
        await flushEdits()
        guard !hasUnsavedEdits else { return }
        isImporting = true
        defer { isImporting = false }
        do {
            let queued = try await store.enqueue(selections.map { ($0.displayName, $0.source) }, draftID: draftID, retryID: retryID)
            update(queued)
            let ids = retryID.map { [$0] } ?? Array(queued.items.suffix(selections.count).map(\.id))
            for (selection, id) in zip(selections, ids) {
                guard !deletedIDs.contains(draftID) else { break }
                do {
                    let representation = try await selection.load()
                    defer { if representation.temporary { try? FileManager.default.removeItem(at: representation.url) } }
                    let completed = try await store.importFile(representation.url, itemID: id, draftID: draftID)
                    update(completed)
                } catch {
                    // If the draft was deleted during transfer, fail also refuses to recreate it.
                    if let failed = try? await store.fail(id, draftID: draftID, failure: (error as? ImportFailure) ?? .unavailable) {
                        update(failed)
                    } else if !deletedIDs.contains(draftID) {
                        errorMessage = String(localized: "Draft storage is unavailable. Try again.")
                    }
                }
            }
        } catch { errorMessage = String(localized: "Draft storage is unavailable. Try again.") }
    }
}

enum EditorPresentation {
    static func usesInspector(width: Double, height: Double, accessibilityText: Bool) -> Bool {
        width >= 1000 && height >= 500 && !accessibilityText
    }
}
