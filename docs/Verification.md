# Phase 3 verification — 2026-11-28

Two to six imported photos now have two or three actual-photo layout suggestions
at every supported ratio. One tap applies a choice; 1:1, 4:5 and 9:16 changes
preserve the chosen template and frame assignments. Rotation affects workspace
presentation only. Layouts survive reopening, reconcile count changes and recover
legacy/retired assignments without discarding photos. Empty/single-photo drafts
link to the existing Photos tool.

Principal files: `Models/CollageLayout.swift`, `Services/DraftStore.swift`,
`Models/DraftSession.swift`, `Views/EditorView.swift`, the String Catalog,
both test targets and `docs/Development.md`. The project includes the new pure
geometry source; the shared scheme and unsigned workflow remain unchanged.

Assumptions: older drafts default to 4:5; each template family supports all three
ratios; import order breaks equal assignment scores. Geometry and names are
catalog values, while template ID, ratio and ordered asset IDs are document data.
Manual crop offsets, spacing controls, canvas background and export remain later
phases.

## Phase 3 automated evidence

Xcode 27.2 (27B52), iOS Simulator 27.2, Debug unless stated otherwise. Every
command sets `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`; the
machine-wide selection is unchanged. Commands:

```sh
xcodebuild test -project src/TravelFrames.xcodeproj -scheme TravelFrames \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=latest' \
  CODE_SIGNING_ALLOWED=NO
bash scripts/test.sh iPhone
bash scripts/test.sh iPad
xcodebuild build -project src/TravelFrames.xcodeproj -scheme TravelFrames \
  -configuration Release -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/travelframes-phase3-release CODE_SIGNING_ALLOWED=NO
```

| Check | Observed result |
| --- | --- |
| Exact unsigned pipeline command, iPhone 17 / iOS 27.2 | Passed: 14 unit + 6 UI tests, zero failures |
| `bash scripts/test.sh iPhone`, iPhone 17e / iOS 27.2 | Passed: 14 unit + 6 UI tests, zero failures; both bundle identifiers correct |
| `bash scripts/test.sh iPad`, iPad mini (A20 Pro) / iOS 27.2 | Passed: 14 unit + 6 UI tests, zero failures; both bundle identifiers correct |
| Unsigned Release simulator build | Passed |
| Project plist, String Catalog JSON, shell syntax, `git diff --check` | Passed |
| Focused active-selection UI regression on final source | Passed: 1 UI test; selected-frame positions and every photo pixel sample preserved |

Device result bundles: `build/Tests-20261128-215836.xcresult` (phone) and
`build/Tests-20261128-215609.xcresult` (tablet). The pipeline-equivalent bundle is
`/Users/sebastianjensen/Library/Developer/Xcode/DerivedData/TravelFrames-fvkuzgzdfhsivzfjvtslibzgsszr/Logs/Test/Test-TravelFrames-2026.11.28_21-59-33-+0100.xcresult`.
Final run logs are `/tmp/travelframes-phase3-pipeline.log`,
`/tmp/travelframes-phase3-iphone-verified.log` and
`/tmp/travelframes-phase3-ipad-verified.log`. An earlier overlapping run was
interrupted during simulator app launch; the table records completed reruns.
The final active-selection no-op adjustment was checked with the focused UI
journey after the full suites, including frame positions and pixel samples.

Unit tests cover all 15 count/ratio combinations, distinct alternatives, exact
asset coverage, finite positive frames, bounds, summed coverage and nonoverlap.
Crop/ranking checks include oriented dimensions, deterministic ordering, unknown
sizes, the central 3000×3000 crop and the 810-pixel shared boundary. Production
store tests switch ratios, reopen and add a fourth image. Codable tests cover
missing layout fields, retired IDs and incomplete drafts.

The German UI journey uses controlled imports through the production store,
applies a suggestion, changes to 9:16, rotates, returns to the overview and
relaunches. It checks selected accessibility state, restored ratio and imported
photo count. A pixel sample at each fixture's center asserts that every frame
actually draws its orange test image, catching clipping independently of the
accessibility tree. Existing import, cancellation, retry, original opening,
deletion, English/German navigation, dark appearance, large text and inspector
regressions remain in the suite.

Visual QA caught a SwiftUI stack clipping error that geometry-only tests could
not detect. The shared preview stack now explicitly occupies the complete canvas
before clipping. The new pixel assertion protects against recurrence. German
suggestion labels wrap instead of truncating. The final iPad mini screenshot
was visually inspected: both cells draw their imported images, the canvas
keeps 9:16 and the active suggestion has a visible checkmark and border. Debug preview fixtures provide two
portraits, a wide lead plus details, and six mixed images with circle/edge markers.
Preview definitions compile; interactive Xcode previews were not rendered.

Hosted GitHub Actions execution remains a check for the developer's next pull
request. Real iPad mini/Photos/peripheral checks in the Phase 2 procedure remain
manual; simulator results do not establish external provider behavior. The three acceptance checkboxes in issue #3 were marked complete after the
checks passed; the issue remains open. No Git staging, commits, branches,
pushes or pull requests were created.

---

# Phase 2 verification — 2026-11-28

The app now imports Photos and Files selections into durable local drafts,
shows recent drafts, opens originals, retries individual failed selections and
deletes only the selected draft's app-owned data. Stable item IDs preserve
selection order across retries and relaunches. Originals retain original raster
dimensions and orientation; bounded upright thumbnails are regenerable.

Principal changes are in `Services/DraftStore.swift`, `Services/PhotoPickers.swift`,
`Models/DraftSession.swift`, `Views/EditorView.swift`, `Views/OverviewView.swift`,
the English/German String Catalog, app startup and both test targets. The shared
scheme includes the new sources; the unsigned CI command remains unchanged.
`docs/Development.md` documents schema version 1, recovery and the Phase 3
contract. `AGENTS.md` now describes the implemented persistence boundary.

## Automated evidence

Toolchain: Xcode 27.2 (27B52), selected per command with
`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`. Deployment target
remains iOS/iPadOS 26.0. The machine-wide Xcode selection is unchanged.

| Command/check | Observed result |
| --- | --- |
| CI's exact unsigned `xcodebuild test -project src/TravelFrames.xcodeproj -scheme TravelFrames -destination 'platform=iOS Simulator,name=iPhone 17,OS=latest' CODE_SIGNING_ALLOWED=NO` | Passed: 10 unit + 5 UI tests, zero failures; iPhone 17 / iOS 27.2 |
| `bash scripts/test.sh iPhone` | Passed: 10 unit + 5 UI tests, zero failures; iPhone 17e / iOS 27.2; Debug/Release bundle identifiers correct |
| `bash scripts/test.sh iPhone` | iPhone 17e, iOS 27.2, Debug | 37 unit + 10 UI tests passed; Debug/Release identifiers passed |
| `bash scripts/test.sh iPad` | Passed: 10 unit + 5 UI tests, zero failures; iPad mini (A20 Pro) / iOS 27.2; Debug/Release bundle identifiers correct |
| Release `xcodebuild build`, generic iOS Simulator, unsigned | Passed |
| Project plist lint, String Catalog JSON parsing, `bash -n scripts/test.sh`, `git diff --check` | Passed |
| `xcodebuild -showdestinations` and `xcrun simctl list devices available` | Installed compatible phone and tablet simulators discovered |

The iPhone script result bundle is `build/Tests-20261128-205830.xcresult`.
The final iPad result bundle is `build/Tests-20261128-210131.xcresult`.
The subsequent Files directory/link validation is included in the final tablet
and CI reruns.

The passing CI-equivalent result bundle is
`/Users/sebastianjensen/Library/Developer/Xcode/DerivedData/TravelFrames-fvkuzgzdfhsivzfjvtslibzgsszr/Logs/Test/Test-TravelFrames-2026.11.28_21-03-54-+0100.xcresult`.
Xcode reported approximately 168 seconds for that test operation, including
startup; this is local execution, not hosted CI timing. The workflow and shared
scheme still run both unit and UI targets without signing.

The Release command used `-configuration Release -destination
'generic/platform=iOS Simulator' -derivedDataPath
/tmp/travelframes-phase2-release CODE_SIGNING_ALLOWED=NO` with the same project
and scheme. Both device scripts also assert the main app bundle identifier in
Debug and Release. All commands use the `DEVELOPER_DIR` above.

Screenshots exported from the passing phone and final iPad result bundles were
visually inspected.
The German dark/large-text partial result keeps both successful thumbnails
visible while the tool panel scrolls to the failed filename and wrapped retry
action. The failure icon and completed thumbnails distinguish outcomes.
This is simulator screenshot evidence. It does not replace the pending
VoiceOver or physical-device checks below.

Ten unit tests cover the existing shell and the new persistence behavior:

- Mixed Photos-provider HEIC plus Files JPEG, with separate import sessions,
  unchanged first asset ID, original 120 × 80 encoded dimensions and 80 × 120
  oriented dimensions. The test removes the source directory, creates a new
  store instance, opens both full-resolution originals and regenerates a missing
  upright portrait thumbnail.
- Partial success with a truncated PNG and duplicate JPEG display names carrying
  distinct IDs and content; targeted retry preserves all item IDs and positions,
  adds exactly one asset and rejects a repeated retry of a completed item.
- Missing second source in a three-item batch, successful earlier/later items,
  repaired-source retry, and deletion isolation across two drafts.
- A finalized unreferenced original and abandoned staging file at the deliberate
  copy-before-manifest interruption point. Reopening removes both, restores the
  pending item as interrupted and leaves source data untouched.
- Injected failure immediately before manifest publication, plus empty, directory, symbolic-link and
  non-image inputs, zero/one-photo reopening and over-capacity rejection.
- Deletion while a provider is suspended: its late completion cannot recreate
  the disk directory or overview row.

Five UI tests retain Phase 1 English/German rotation, inspector and accessibility
navigation coverage. Two import flows (English and German with large text/dark
appearance) exercise canceling each picker, successive imports, a partial result,
targeted retry, relaunch from the same store, opening an original, native delete
confirmation and removal from the overview. The Debug-only deterministic picker
feeds the production copy/store path and uses an isolated test store.

An overlapping tablet/phone run encountered simulator automation failures around
relaunch and was stopped; device-script runs are verified sequentially.
Initial UI runs exposed inherited accessibility identifiers and an ambiguous
query for the destructive confirmation button. Identifiers are now attached to
the intended controls, and the test targets the actual confirmation. The dialog
captures its draft through `presenting:`. Imports start after sheet dismissal so
capacity/storage feedback can be presented reliably. Intentional corrupt-image
fixtures can emit ImageIO decode diagnostics; those tests assert a per-item
failure and consistent manifest.

## Acceptance limits and physical checks

The real Photos UI, cloud-only providers, security-scoped external volumes and
cable removal need physical verification. The automated Photos test exercises
an NSItemProvider representation; the Files tests use temporary local provider
paths and injected failures. They do not establish actual drive behavior.
The step-by-step physical iPad mini/offline/SSD procedure is in
`docs/Development.md`. Those steps remain **pending**.

Issue #2’s draft-deletion acceptance checkbox was marked complete after unit and
English/German UI verification on phone and tablet. The three criteria involving
real Photos/drive selection or disconnection remain unchecked pending the
physical procedure, although their software paths have automated coverage.
The issue remains open.

Also pending: real VoiceOver focus and keyboard traversal, iPad multitasking,
iOS 26 runtime/device coverage, and hosted GitHub Actions execution after a
developer-controlled push/PR. No commits, branches, pushes, PRs or issue-state
changes were performed. Preview fixtures were supplied, including the German
partial-import state; previews were not rendered as acceptance evidence.

---

# Phase 1 verification — 2026-11-28

The results below record the original device-matrix verification. CI has since
been aligned with Image Sortr: one `Build and Test` job runs both test targets
through a direct `xcodebuild test` on iPhone 17, with Xcode's default scheduling.
The extended phone/tablet script remains available locally. See
`docs/Development.md` for the current PR command; hosted timing must be measured
on the next pull request.

The simplified CI command was executed locally on 2026-11-28 with Xcode 27.2
and the iPhone 17 / iOS 27.2 simulator: **3 unit tests and 3 UI tests passed,
zero failures** (`TEST SUCCEEDED`). The UI cases took approximately 42 seconds;
Xcode reported approximately 103 seconds for the test operation including
simulator/runner startup. This is not a hosted CI timing comparison. YAML was
parsed and compared with the local Image Sortr workflow, allowing only the
workflow name and TravelFrames project/scheme substitutions; it matched.

## Implementation

The production path is overview → New Collage → blank editor → native Back.
English and German catalogs, compact tools, a collapsible wide inspector,
adaptive work surfaces and accessibility selection traits are implemented.
Drafts remain in memory; importing and persistence are Phase 2 work.

Principal files:

- `src/TravelFrames.xcodeproj`: universal app, unit/UI targets and shared scheme.
- `src/TravelFrames/Models/DraftSession.swift`: draft identity, lifecycle and tool state.
- `src/TravelFrames/Views/OverviewView.swift` and `EditorView.swift`: normal navigation and adaptive editor.
- `src/TravelFrames/Resources`: English/German catalog and appearance-aware colors.
- `tests/TravelFramesTests` and `tests/TravelFramesUITests`: state, resources and navigation regressions.
- `scripts/test.sh` and `.github/workflows/build-and-test.yml`: local/PR verification.
- `AGENTS.md` and `docs/Development.md`: contributor conventions and Phase 2 handoff.

The layout uses available dimensions, with an inspector at 1000+ points wide
and 500+ points high. Accessibility text uses compact tools. The canvas color
is a UI surface in this phase; exported background color will be document data.

## Executed checks

Toolchain: **Xcode 27.2 (27B52)**, selected with the process environment
`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`. The machine's global
Xcode selection was left unchanged. Simulator tests use iOS 27.2 and unsigned
builds. The project deployment target remains iOS/iPadOS 26.0.

| Command/check | Result |
| --- | --- |
| `xcodebuild -list -project src/TravelFrames.xcodeproj` | Shared TravelFrames scheme and all three targets discovered |
| `xcodebuild -showdestinations -project src/TravelFrames.xcodeproj -scheme TravelFrames` | Compatible installed phone/tablet simulators discovered |
| Debug and Release `-showBuildSettings -json`, asserted by the test script | Main app identifier equals `de.tsjdev-apps.travelframes` in both configurations |
| `bash scripts/test.sh iPhone` | iPhone 17e, iOS 27.2, Debug | 37 unit + 10 UI tests passed; Debug/Release identifiers passed |
| `bash scripts/test.sh iPad` | Passed: 3 unit tests + 3 UI tests, zero failures, iPad mini (A20 Pro) |
| `bash scripts/test.sh iPhone` | Passed: 3 unit tests + 3 UI tests, zero failures, iPhone 17e |
| Release build with generic iOS Simulator destination and `CODE_SIGNING_ALLOWED=NO` | Passed |
| Project plist lint, workflow YAML parsing, `bash -n scripts/test.sh`, `git diff --check` | Passed |

The Release build command was:

```sh
xcodebuild build -project src/TravelFrames.xcodeproj -scheme TravelFrames \
  -configuration Release -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/travelframes-release CODE_SIGNING_ALLOWED=NO
```

All three UI cases create a draft through the normal button, select Photos,
rotate to landscape and back, check unchanged draft identity and tool selection,
and return to the overview. Standard-text cases run in English/light and
German/light. The third runs in German/dark with accessibility text size 1.
On iPad, standard-text cases also collapse and reopen the inspector.
Draft identity is exposed to automation only through an explicit Debug test
launch flag; production VoiceOver does not announce the UUID.

The resource test resolves compiled catalog colors in both appearances and
checks opacity and distinct workspace/canvas surfaces. This protects against
invisible surfaces caused by incorrectly formatted catalog components.

Result bundles contain portrait and landscape screenshots for all UI cases.
The iPad German light/wide and German dark/accessibility/portrait screenshots
were exported and visually inspected: canvas edges, selected-tool checkmarks,
labels and native back navigation are visible. This is simulator screenshot
review; the SwiftUI previews were supplied but not rendered during this task.
The final phone German dark/accessibility landscape screenshot was also
inspected: the short canvas caption fits and all tool labels and the selection
checkmark remain visible; the tool description is available by scrolling.

Final iPad result bundle: `build/Tests-20261128-195643.xcresult`.
Final iPhone result bundle: `build/Tests-20261128-195834.xcresult`.

## Remaining acceptance checks

- Actual iPad multitasking at a narrow window width, including safe-area behavior,
  needs manual review. Full-screen mini portrait and automated compact-layout
  decisions passed; those do not constitute a real multitasking-window test.
- VoiceOver reading/focus restoration, hardware keyboard traversal and system
  Reduce Motion/Transparency settings need device/manual review.
- iOS 26 and an older small iPhone/physical iPad mini were not exercised. The
  available simulator models and runtime are identified above.
- Hosted GitHub Actions execution awaits a developer-controlled commit/push or
  pull request. Both matrix commands are exercised locally; no Git operations
  were performed by the agent.

Issue acceptance items are checked only for completed, evidenced work. The
localization/appearance/narrow-window item stays open for the actual narrow
iPad multitasking check. The app shell for that presentation is implemented.

## Phase 4 editing and styling — 2026-11-28

Final verification used Xcode 27.2 (27B52), Debug, unsigned simulator builds,
and iOS 27.2. Set `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`
for these commands; the machine's default selection is Command Line Tools.

| Command | Destination | Result |
| --- | --- | --- |
| `xcodebuild test -project src/TravelFrames.xcodeproj -scheme TravelFrames -destination 'platform=iOS Simulator,name=iPhone 17,OS=latest' -derivedDataPath build/Phase4CI CODE_SIGNING_ALLOWED=NO` | iPhone 17, iOS 27.2 | Passed: 19 unit + 7 UI tests, zero failures |
| `bash scripts/test.sh iPhone` | iPhone 17e, iOS 27.2 | Passed: 19 unit + 7 UI tests, zero failures |
| `bash scripts/test.sh iPhone` | iPhone 17e, iOS 27.2, Debug | 37 unit + 10 UI tests passed; Debug/Release identifiers passed |
| `bash scripts/test.sh iPad` | iPad mini (A20 Pro), iOS 27.2 | Passed: 19 unit + 7 UI tests, zero failures |

Both local scripts also verified `de.tsjdev-apps.travelframes` in Debug and
Release. The shared scheme includes both test targets. The PR workflow retains
its direct unsigned simulator command and 20-minute timeout; hosted Actions
execution awaits a developer-controlled push/PR.

Final result bundles:

- CI-equivalent: `build/Phase4CI/Logs/Test/Test-TravelFrames-2026.11.28_22-39-21-+0100.xcresult`
- Phone: `build/Tests-20261128-224115.xcresult`
- Mini: `build/Tests-20261128-224137.xcresult`

Unit evidence covers upright square/portrait crop rectangles, 2× zoom,
overscroll, zooming out after a corner pan, isolated crop edits/reset, swapping
between different frame aspects, canceled/invalid replacement, replacement at
six-photo capacity, manifest failure before replacement publication, original
cleanup, ordered edit saves, retained unsaved state, reopening and Phase 3
manifests without crop/style fields. Geometry tests cover every template/ratio
with maximum style values, exact zero seams, independent gap/margin values and
radius bounds. Partial/unsupported style values resolve to complete defaults.

The editor UI test imports three generated photos through the production store,
selects the main frame, adjusts zoom and vertical position through controls,
cancels a swap, swaps the details by taps, changes all four style values, and
relaunches in dark appearance. It checks restored zoom, position, assignments
and style through controls/accessibility values. Existing English/German,
rotation, inspector, import recovery, original viewing and deletion tests pass.
German accessibility navigation now also exercises accessibility5 (largest text);
import recovery retains its accessibility1 case. All 27 new catalog entries have
English and German translations. `git diff --check` and catalog JSON validation
passed.

Screenshots from the passing CI run were exported to
`build/phase4-ci-screenshots/`. The restored dark phone editor was visually
inspected: the collage remains visible above the scrolling style controls,
the tool selector stays reachable, and margins, internal gaps, rounded corners
and the selection checkmark are visible. The mini restoration screenshot was
also inspected. Largest-text German landscape navigation keeps the canvas and
tool controls present; its empty-canvas caption truncates in the very small
preview. The canvas retains its complete accessibility name. These are simulator
screenshots, not rendered SwiftUI previews. Supplied preview fixtures include
zero gaps/square corners, colored rounded borders, a selected noncentered
portrait and compact German swap targets.

Remaining manual checks: VoiceOver reading/focus and gesture alternatives with
VoiceOver actually enabled; populated editing at maximum text in a real narrow
iPad multitasking window; physical Photos/Files providers and disconnected
storage; and an iOS 26 runtime/device. Available local test runtimes were newer.
The four issue acceptance items are implemented and backed by the unit/UI
checks above; these manual checks describe the limits of simulator evidence.

## Phase 5 Photos export — 2026-11-28

Implemented the editor's localized Save to Photos format sheet, immutable
in-memory snapshot, protected local original reads, pixel renderer, add-only
Photos writer and explicit error recovery. Principal new source:
`src/TravelFrames/Services/CollageExport.swift`; the editor, Xcode resource/source
membership, bilingual catalogs and both test targets are extended. No changes to
the shared scheme or PR workflow are needed: both test targets already run in CI.

Output is opaque sRGB JPEG (quality 0.90) or PNG, at 1080 × 1080, 1080 × 1350 or
1080 × 1920 pixels. Export uses the preview's shared geometry without workspace
state or chrome. Private source links/copies survive replacement/deletion; one
source bitmap is decoded at a time, and an estimated decode exceeding 32 million
pixels fails explicitly. Source GPS and private EXIF fields are not copied.
New dimension/color-space fields generated by the encoder are permitted.

The tests use independent expected pixel locations for the 30 px outer margin,
12 px seam and 504 px lower columns. Both encodings cover frame order, background,
margin, inner gaps, clipping, isolated crop edits and off-center landmarks.
All eight EXIF orientations, including mirroring, are checked against independent
transforms. The controlled mixed-source case imports Photos-tagged HEIC and
Files JPEG, edits a three-photo layout, removes provider sources, reopens from
local storage and saves through the controlled writer. This proves offline local
storage/render flow, not a physical external drive or a real Photos-library write.

Controller coverage includes first-use authorization, denial before decoding,
restriction, decode failure after authorization, missing originals, failed writes,
resource cleanup and deliberate retry. A held writer verifies that state remains
writing until confirmation and rejects repeated taps both before and during the
write. In-memory edits are captured before persistence, and a pinned snapshot
still renders after deletion of its owning draft. The controller never mutates
the draft on success or failure.

Toolchain: Xcode 27.2 (27B52), unsigned Debug simulator tests on iOS 27.2.
Commands set `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`; the
machine-wide Xcode selection remains unchanged. Simulator service access required
running Xcode outside the execution sandbox. The compiled `de.lproj/InfoPlist.strings`
contains the German add-only purpose string. JSON/catalog validation, project
plist lint, shell syntax and `git diff --check` passed. Release simulator build
passed with:

```sh
xcodebuild build -project src/TravelFrames.xcodeproj -scheme TravelFrames \
  -configuration Release -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/Phase5Release CODE_SIGNING_ALLOWED=NO
```

The initial focused export run identified a test assertion that incorrectly
forbade encoder-generated EXIF dimension/color-space fields. The corrected
assertion checks private source fields instead. No pixel assertion failed in
that run. Final completed suite evidence is recorded below.

Physical acceptance remains open: real Photos add-only first-use/denial UI,
exact saved resource type/dimensions on hardware, and a Photos-plus-external-drive
composition saved offline after disconnect/relaunch. A paired physical mini was
listed, but no signed device deployment or physical drive/library workflow was
performed. Follow `docs/Development.md` → Physical acceptance procedure. Simulator
results and controlled writer confirmations are recorded separately from real
Photos behavior. No rendered SwiftUI preview is claimed as test evidence.
Hosted Actions execution awaits a developer-controlled commit/push or PR.

Visual QA: exported test attachments are in `build/phase5-final-screenshots/`.
The rounded 1080 × 1350 reference was inspected: the lead photo's asymmetric
corner/stripe/landmark, two lower source colors, white outer margin, single
internal gaps and all rounded clips are present. The square-corner counterpart
is attached alongside it. German accessibility-size denial and write-failure
screens from `build/phase5-first-screenshots/` were inspected: complete recovery
text, retry, Settings where appropriate, and Close fit. The passing mini success
screen in `build/phase5-progress-screenshots/` shows confirmation and the original
composition behind the sheet. These are simulator screenshots and renderer
attachments; SwiftUI previews were provided but not rendered in this task.

The first complete phone/mini runs each exposed the same UI-test query error:
indeterminate SwiftUI progress was queried as a `ProgressIndicator`. The test now
uses its accessibility identifier with `firstMatch`; the corrected mini case
passed independently, including cancel, PNG choice, progress, writer-confirmed
success and returning to the same draft. Final full reruns supersede those
preliminary failures. No production rendering or save change was needed for that
query correction.

Issue #5: checked the three evidenced criteria for dimensions, reference rendering
and denial/failure recovery. Left the real Photos/external-drive offline criterion
unchecked. The issue remains open. No staging, commits, branches, pushes or PRs
were performed; all source/document changes remain in the working tree.

### Completed final checks

| Check | Destination/configuration | Result |
| --- | --- | --- |
| Pipeline-equivalent full `xcodebuild test` | iPhone 17, iOS 27.2, Debug, unsigned | Passed: 28 unit + 10 UI tests, zero failures |
| `bash scripts/test.sh iPhone` | iPhone 17e, iOS 27.2, Debug, unsigned | Passed: 28 unit + 10 UI tests, zero failures; Debug/Release identifiers correct |
| Full mini rerun using the local script's equivalent command below | iPad mini (A20 Pro), iOS 27.2, Debug, unsigned | Passed: 28 unit + 10 UI tests, zero failures |
| `bash scripts/test.sh iPad` identifier checks | Debug and Release | Both `de.tsjdev-apps.travelframes`; its initial progress-query test failure was superseded by the full corrected mini rerun |
| Unsigned Release simulator build | Generic iOS Simulator | Passed |
| Project plist, bilingual catalogs, shell syntax, `git diff --check` | Working tree | Passed |

Commands for the final full suites (with the Xcode environment above):

```sh
xcodebuild test -project src/TravelFrames.xcodeproj -scheme TravelFrames \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=latest' \
  -derivedDataPath build/Phase5CI CODE_SIGNING_ALLOWED=NO
bash scripts/test.sh iPhone
xcodebuild test -project src/TravelFrames.xcodeproj -scheme TravelFrames \
  -configuration Debug \
  -destination 'platform=iOS Simulator,id=E87CFD6D-DAB6-45F3-8534-71A68E8009D7' \
  -parallel-testing-enabled NO -derivedDataPath build/Phase5MiniFinal \
  -resultBundlePath build/Phase5MiniFinal.xcresult CODE_SIGNING_ALLOWED=NO
```

The final mini command uses a separate derived-data folder so it can run without
sharing the phone script's build database. Its scheme, configuration, device,
unsigned setting and nonparallel test scheduling match `scripts/test.sh iPad`.
Both local script invocations also checked Debug and Release bundle identifiers.

Final result bundles:

- Pipeline: `build/Phase5CI/Logs/Test/Test-TravelFrames-2026.11.28_23-20-37-+0100.xcresult`
- Phone: `build/Tests-20261128-232351.xcresult`
- Mini: `build/Phase5MiniFinal.xcresult`
- Focused mini progress/success check: `build/DerivedData/Logs/Test/Test-TravelFrames-2026.11.28_23-22-44-+0100.xcresult`

Logs are `/tmp/travelframes-phase5-pipeline-final.log`,
`/tmp/travelframes-phase5-iphone-final.log`,
`/tmp/travelframes-phase5-ipad-final.log` and
`/tmp/travelframes-phase5-release.log`. All 102 Localizable catalog entries and
the InfoPlist purpose entry have English and German localizations. Automated
suites remain independent of personal photo libraries and external providers.
No real Photos write, physical disconnected-drive workflow, manual VoiceOver
session or iOS 26 runtime was exercised; available test runtimes were newer.

# Phase 6 Smart Crop verification — 2026-11-29

New local imports start with usable centered framing, then use a reliable face
or salient region without increasing zoom. Manual edits claim ownership even
when they return to center. Delayed results, swaps, replacement, closing and
reopening use asset/draft identity checks and current frame geometry. Older
explicit crops remain established; Reset uses the known default or center while
pending. Preview and export share the committed crop. No production data or
network service is used for analysis.

Principal changes: `Services/SmartCrop.swift`, crop provenance/default fields in
`Models/CollageLayout.swift`, request lifecycle and ownership in
`Models/DraftSession.swift`, localized Reset hint and deterministic previews in
`Views/EditorView.swift`, test-only NASA fixture and both unit test source files.
The shared scheme and unsigned pull-request workflow are unchanged.

## Deterministic evidence

Continuation-controlled tests hold analysis until a real session crop command,
replacement, or close/reopen has completed. They await the original blocked
request after release, proving obsolete callbacks cannot change the replacement
or reopened editor. Exact manual crops remain equal in memory, manifest,
render input and after reopening. Other tests cover reliable face ordering,
saliency-only evidence, empty evidence, injected failure, old crop provenance,
minimal translation, impossible containment, swap/ratio remapping and Reset.

The supplied numeric box maps to top-left `(0.70,0.12,0.20,0.24)`; a square crop
of 4000×3000 spans x=0.15...0.90 instead of the centered 0.125...0.875. An
independent encoded-pixel test uses a blue marker at the subject's right edge:
output (1068,200) is blue after Smart Crop; a centered crop would clip that marker.

## Real adapter evidence and limits

Xcode 27.2 (27B52), Debug, iOS/iPadOS Simulator 27.2. The production adapter ran
on iPhone 17, iPhone 17e and iPad mini (A20 Pro) simulators. The test-only public-domain NASA
portrait is placed on the left half of a 1024×512 neutral canvas. Vision selected
a subject in the upper-left region (center x<0.35,y<0.5). The centered square's
left edge at x=256 clipped that subject; the suggested in-bounds square contained
its full horizontal bounds at 1× zoom. Equivalent EXIF-rotated and mirrored
representations retained that position within the documented test tolerance,
and all three encoded exports succeeded. Fixture provenance is recorded beside
the fixture; it is absent from the production app bundle.

Initial simulator inference reported Vision error 9 (inference context creation).
Using a supported CPU compute device for simulator requests resolved it. Physical
devices retain Vision's normal compute-device choice. Early development runs
also caught and resolved asynchronous test assumptions and manual crop metadata
mutation. A superseded phone test run overlapped a unit run on the same simulator
and was discarded; final acceptance uses the subsequent complete runs.

The three named Smart Crop previews use drawn anonymous portrait fixtures and
controlled bounds. Their source compiles; no rendered SwiftUI preview is claimed
as acceptance evidence. Geometry, real detection and exported pixels are checked
by distinct tests. No physical-device performance measurement, airplane-mode
check, real Photos write or peripheral-provider check was performed in this
phase. Follow the Phase 6 physical procedure in `Development.md` before hardware
acceptance. Phase 7 should use a three-photo Story composition with a visibly
manual 2× portrait crop, close/relaunch it, then compare editor and export.

The final subjectless-landscape check uses a generated uniform 600×300 source.
The production face/saliency path leaves x/y at 0.5, marks analysis complete,
exports the centered image and permits a subsequent manual 2× crop. It passed on
iPhone 17e and iPad mini. This establishes a local subjectless fallback; it does
not replace the physical airplane-mode landscape procedure.

## Commands and observed results

All commands set `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` and
`CODE_SIGNING_ALLOWED=NO`. The machine-wide Xcode selection is unchanged.

| Check | Destination/configuration | Result |
| --- | --- | --- |
| CI-equivalent `xcodebuild test -project src/TravelFrames.xcodeproj -scheme TravelFrames -destination 'platform=iOS Simulator,name=iPhone 17,OS=latest' -derivedDataPath build/Phase6CPU CODE_SIGNING_ALLOWED=NO` | iPhone 17, iOS 27.2, Debug | 36 unit + 10 UI tests passed |
| `bash scripts/test.sh iPhone` | iPhone 17e, iOS 27.2, Debug | 37 unit + 10 UI tests passed; Debug/Release identifiers passed |
| `bash scripts/test.sh iPad` | iPad mini (A20 Pro), iPadOS 27.2, Debug | 36 unit + 10 UI tests passed; Debug/Release identifiers passed |
| Final `xcodebuild test` with `-only-testing:TravelFramesTests` and `-destination 'platform=iOS Simulator,id=E87CFD6D-DAB6-45F3-8534-71A68E8009D7'` | iPad mini (A20 Pro), iPadOS 27.2, Debug | All 37 final unit tests passed, including the subsequently added subjectless-landscape check and final cache pruning |
| `xcodebuild build -project src/TravelFrames.xcodeproj -scheme TravelFrames -configuration Release -destination 'generic/platform=iOS Simulator' -derivedDataPath build/Phase6Release CODE_SIGNING_ALLOWED=NO` | Universal simulator, Release | Build passed |
| `git diff --check` | Working tree | Passed |

The final iPhone script passed the complete 37-unit-test suite and 10 UI tests, including the
additional landscape check. The final cache cleanup was followed by another
complete 37-unit-test pass on iPad mini. Earlier complete runs had 36 unit tests. Hosted
GitHub Actions was not triggered because no branch, push or pull request was
requested. The existing workflow invokes the same shared scheme and includes
all test targets and the new test-only resource.

Result bundles for the script runs are under ignored `build/Tests-*.xcresult`;
the CI-equivalent and targeted runs are under `build/Phase6CPU/Logs/Test/`.
The current Debug simulator app is
`build/DerivedData/Build/Products/Debug-iphonesimulator/TravelFrames.app`.
Use that working-tree build and the three-photo Story sample described above for
the Phase 7 simulator handoff; physical installation requires developer signing.
Issue #6's first three acceptance checkboxes were updated after verification.
The issue remains open and its airplane-mode checkbox remains unchecked.
