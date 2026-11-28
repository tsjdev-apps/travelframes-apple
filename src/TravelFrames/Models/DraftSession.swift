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
    private var loaded = false
    private var creating = false
    private var deletedIDs: Set<UUID> = []

    init(store: DraftStore = DraftStore(root: DraftStore.applicationRoot), makeID: @escaping () -> UUID = UUID.init) {
        self.store = store
        self.makeID = makeID
    }

    func refresh() async {
        do { recentDrafts = try await store.loadAll(); loaded = true }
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
    func closeDraft() { activeDraft = nil }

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
        do { update(try await store.setLayout(draftID: draftID, templateID: templateID, ratio: ratio)) }
        catch { errorMessage = String(localized: "Draft storage is unavailable. Try again.") }
    }

    func remove(_ itemID: UUID, draftID: UUID) async {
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
