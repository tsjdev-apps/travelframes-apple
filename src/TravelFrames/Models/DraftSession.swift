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
    private var loaded = false
    private var creating = false
    private var deletedIDs: Set<UUID> = []

    init(store: DraftStore = DraftStore(root: DraftStore.applicationRoot), makeID: @escaping () -> UUID = UUID.init) {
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

    func open(_ draft: CollageDraft) { selectedTool = .layout; activeDraft = draft }
    func closeDraft() { persistEdits(); activeDraft = nil }

    func edit(_ change: (inout CollageDraft) -> Void, completed: Bool = true) {
        guard var draft = activeDraft, !isImporting else { return }
        change(&draft)
        draft.reconcileLayout()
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
        edit({ draft in
            if draft.crops == nil { draft.crops = [:] }
            draft.crops?[assetID] = crop
        }, completed: completed)
    }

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
        if activeDraft?.id == draft.id { activeDraft = draft }
        recentDrafts.removeAll { $0.id == draft.id }
        recentDrafts.insert(draft, at: 0)
    }

    func delete(_ id: UUID) async {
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
