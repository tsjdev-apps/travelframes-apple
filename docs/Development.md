# Development and Phase 6.5 handoff

TravelFrames requires Xcode 26+ with an installed iOS 26+ simulator runtime.
The app uses Swift 6 and supports iPhone and iPad. Open
`src/TravelFrames.xcodeproj`, choose the shared `TravelFrames` scheme and an
installed simulator. Debug and Release both use the app identifier
`de.tsjdev-apps.travelframes`. Device signing is configured by the developer;
the repository does not contain a team or signing identity.

## Run the pull-request checks

If `xcodebuild -version` reports Command Line Tools, select Xcode for this shell:

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodebuild -list -project src/TravelFrames.xcodeproj
xcodebuild -showdestinations -project src/TravelFrames.xcodeproj -scheme TravelFrames
xcrun simctl list devices available
xcodebuild test -project src/TravelFrames.xcodeproj -scheme TravelFrames \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=latest' \
  CODE_SIGNING_ALLOWED=NO
```

The `Build and Test` job follows Image Sortr: one macOS job, a checkout and a
direct unsigned `xcodebuild test` on iPhone 17 with the latest installed runtime.
It runs both unit and UI test targets and fails when xcodebuild fails. The job
runs for pull requests targeting `main` and has a 20-minute timeout. Xcode uses
its default test scheduling; CI does not duplicate the suite across a device
matrix or upload result bundles. Results remain available in the Xcode build
logs. Hosted execution and timing must be checked on the next pull request.

## Additional local checks

```sh
bash scripts/test.sh iPhone
bash scripts/test.sh iPad
```

The local script checks the resolved main-app bundle identifier in both configurations,
then builds and runs both test targets. It selects an available simulator running
iOS 26 or later, preferring an iPad mini for tablet tests. Select an explicit
installed destination with:

```sh
SIMULATOR_ID='<available-UDID>' bash scripts/test.sh
```

The local script's equivalent test command is:

```sh
xcodebuild test -project src/TravelFrames.xcodeproj -scheme TravelFrames \
  -configuration Debug -destination 'platform=iOS Simulator,id=<available-UDID>' \
  -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO
```

The script propagates the xcodebuild exit status, including test failures.
Local result bundles are in the ignored `build/` directory. If no suitable runtime exists,
the script fails with an installation hint; install one in Xcode Settings >
Components and rerun. Tests use local generated images and injected picker results, without accessing personal libraries, mounted drives, a network or an account.

## Current flow and architecture

Overview → **New Collage / Neue Collage** → **Add Photos / Fotos hinzufügen**
opens the image-only system Photos picker directly. The Photos tool adds more
images; selecting a frame exposes crop, reset, swap, inspection and **Replace Photo /
Foto ersetzen**. Replacement accepts one photo even at capacity and preserves the old
asset/crop until success. Layout's empty prompt opens Photos directly too.

`DraftSession` owns draft identity, selected tool and import progress. Views own
inspector expansion and presentations. Navigation retains stable draft IDs through
manifest updates. At width ≥1000, height ≥500 and standard text, tools use a trailing
collapsible inspector. Otherwise the scrollable tools sit below the visible canvas.
Accessibility sizes scroll the tool selector with the controls. Native Back stays available.

Recent draft tiles reserve a 4:3 preview region, use actual composition crops and
stable draft IDs, and keep deletion secondary with confirmation. New Collage stays
in a bottom safe-area action. Opaque semantic cards use 16-point padding and a
22-point UI radius, independent of the persisted photo radius. Selection has an
outline/checkmark and an accessible selected trait. The chooser reserves its checkmark
space; import progress reserves a row. Production inherits live system appearance;
obsolete stored theme preferences have no reader. Only explicit Debug test arguments
and developer previews can force appearance. Document background colors remain sRGB content.

`PhotoPicker` uses PHPicker ordered image selection and current representation,
without broad library authorization. Full-resolution representations are copied
before provider URLs expire. Six slots include failed/pending items. Add selection
is limited to remaining capacity; replacement and retry use one image. Cancellation
makes no draft command. Unavailable cloud-only images offer re-selection in Photos.

Every retry reopens Photos, including failed serialized `files` items. `DraftStore`
updates the existing failed item's name and actual source while retaining its ID and
position; successful items cannot be retried/duplicated. The legacy source enum,
internal file copy helper, security-scope handling and decoder remain for old drafts
and test fixtures. There is no production document picker, drop, share import,
file exporter or share-sheet output. Completed old originals stay local and do not
need their original drive. Missing originals become recoverable failed items.

About is immediately available offline from overview and editor. Contact constants
are centralized in `Views/AboutView.swift`, verified against Image Sortr's
`ApplicationInformation.swift`: website `https://www.tsjdev-apps.de`, LinkedIn
`https://www.linkedin.com/in/thomassebastianjensen/`, X `https://x.com/tsjdevapps`,
and `apps@tsjdev-apps.de`. Mail uses URLComponents with subject `TravelFrames Feedback`;
rejection offers explicit copying and keeps About open. No attachment or send operation
is performed. Version/build come from the running bundle with localized fallbacks.

About and export measure only intrinsic scroll content plus their fixed dismissal
header. Native fitting form sizing caps the viewport and enables scrolling on short
windows/large text. The Photos picker retains system sizing; original inspection
uses a large native sheet. Short confirmation/recovery uses native dialogs/alerts.
Export retains format, dimensions and one action, reserves ordinary status space and
uses the existing single-save controller. Dismissal restores the invoking toolbar focus.

## Storage format and recovery

`Services/DraftStore.swift` serializes disk mutations in an actor, away from the
UI actor. Processing is bounded to one item at a time, including provider
transfers. Application Support contains `TravelFrames/Drafts/<draft UUID>/`:

- `draft.json`: atomic Codable JSON, `schemaVersion: 1`, stable draft ID,
  modification date and ordered `items`. Each item has a UUID, useful display
  name, source kind, optional completed `asset`, and optional failure code.
  Pending means neither asset nor failure is set. Provider URLs and Photos
  identifiers are not persisted.
- `originals/<asset UUID>`: original, unchanged JPEG, HEIC or PNG bytes. The
  extensionless relative path is independent of filenames and display names.
  ImageIO verifies the actual type, completion status and positive dimensions,
  then successfully decodes an orientation-aware thumbnail before publication.
  Directories and symbolic links are rejected before copying.
- `thumbnails/<asset UUID>.jpg`: regenerable, upright previews bounded to
  480 pixels. They are colocated with the draft for bounded cleanup. They are
  not authoritative originals and can be regenerated on reopening.

The pending record is committed before loading a provider. Each source is copied
to a unique `.staging` file, inspected, and moved to its final UUID path before an
atomic manifest write publishes it. A write failure removes that item's local
bytes and preserves previous items. On relaunch, unreferenced originals and
staging files are removed within each readable owning draft. Pending items turn
into retryable interrupted results. A crash after the copy but before manifest
publication therefore returns to the last committed manifest rather than
claiming the orphan as an imported photo. Missing referenced originals become
retryable. Unsupported schemas are retained untouched and omitted from the
current overview; no migration from Phase 1 is needed because it had no disk
format. Thumbnails are regenerated when absent. A malformed manifest is retained
for diagnosis rather than deleted.

The store never awaits a provider during a disk mutation. Deletion is serialized
with copies, and a late provider completion must read an existing manifest;
it cannot recreate a deleted directory. The session also ignores late updates
for deleted IDs. Independent drafts always own independent original copies.

## Asset contract for layout and export

Use `CollageDraft.id`, ordered `items` and `assets` (completed items in the same
order), and `PhotoAsset.id`. `PhotoAsset.original` is relative to its draft.
`pixelWidth` and `pixelHeight` describe the original encoded raster;
`orientation` is the ImageIO/EXIF value 1–8, including mirrored orientations.
`displayedWidth` and `displayedHeight` swap axes for values 5–8. Preserve the
orientation transformation when laying out or exporting originals. Thumbnail
pixel dimensions are separate and must never determine export resolution.
The canvas surface remains an interface resource; the exported background
is an independent document value. Layout suggestions and Photos export use this contract.

## Verification and physical-device procedure

Generated JPEG, HEIC and PNG fixtures live only in temporary test directories.
Unit tests use the same Photos provider adapter and production store, verify
original raster dimensions after removing provider files, regenerate a portrait
thumbnail, inject a manifest failure and exercise a deliberate orphan recovery
point. Other cases cover truncated inputs, missing sources, per-item retry,
duplicate filenames, cancellation, capacity and deletion isolation.

The Debug-only deterministic picker feeds editor actions into the production
copy and persistence path. UI tests cancel each source, import in succession,
recover a partial result, relaunch, open the original and delete the draft.
`--ui-testing` uses a separate app-owned test store; only
`--ui-testing-reset` clears that store. Phase 1 English/German, rotation,
inspector and large-text navigation tests remain in the suite. Fixture generation
is never enabled in normal production launches. Previews include a German
large-text partial result built from the production item model.

Physical checks remain necessary:

1. On iPad mini, import local HEIC/JPEG/PNG photos with Photos. Cancel add and
   replacement once, then replace at six-photo capacity. Try an unavailable cloud photo.
2. Close/relaunch in airplane mode and inspect/edit/save app-owned originals. Separately
   reopen a pre-6.5 mixed-origin draft with its drive absent; recovery uses Photos only.
3. Switch the OS appearance with an edited draft, About and export visible. Confirm
   the same crop, selected frame/tool, ratio, background and pending save remain.
4. Check German/large text, narrow windows and portrait/landscape, VoiceOver focus,
   Increased Contrast, Reduce Transparency, keyboard traversal and reachable dismissal.
5. Review fresh cold launches and the installed icon in all system appearances over
   different wallpapers. See `Branding.md` for editable source and renderer previews.

See `docs/Verification.md` for commands and observed evidence. Simulator inputs
do not establish real peripheral/provider behavior. Hosted CI runs on the next
developer-controlled pull request. All Git operations belong to the developer.

## Collage layouts (Phase 3)

After two successful imports, open **Layout / Layout** and tap a photo preview.
Every suggestion contains each completed asset once. The native format menu
switches between 1:1, 4:5 and 9:16. An empty or single-photo layout panel links
back to the Photos tool. Pending and failed imports do not occupy collage frames.

`Models/CollageLayout.swift` owns template geometry, ranking, default crops and
restoration. Coordinates use the upright image and a top-left canvas origin;
frame x/y/width/height are fractions of the canvas, independent of orientation
of the device. `LayoutFrame.rect(in:)` converts shared edges to points or pixels.
For `three.top.v1`, frames are `(0,0,1,0.6)`, `(0,0.6,0.5,0.4)` and
`(0.5,0.6,0.5,0.4)`. At 1080×1350 the shared horizontal edge is 810 pixels.
Future spacing/margin changes belong in this shared geometry boundary.

Aspect-fill uses one uniform scale, centers the upright image and clips to its
frame. A 4000×3000 image in a square shows the central 3000×3000 region.
Zero/unknown dimensions return no crop rather than nonfinite coordinates.
ImageIO transforms source orientation once when making an upright preview.
Ranking maximizes total retained area fraction, including the canvas ratio in
frame aspects. Assignment ties use import order, template ties stable IDs.
Ranking uses metadata only and never Vision or image decoding.

Schema 1 adds optional `canvasRatio` and `layout` fields; absent ratios default
to 4:5. Layout stores a versioned template ID and ordered asset UUIDs. Normalized
frames, scores, preview sizes and localized names are derived, never persisted.
Ratio changes retain the existing assignment and template, independently of
reranking. Tapping the active suggestion preserves that visible assignment. Import/removal and reopening reconcile incompatible or retired IDs
with a deterministic available suggestion while retaining every completed photo.
Cancellation/failure preserves the previous composition. Incomplete drafts have
no layout. Unsupported schemas remain untouched as before.

Add templates in `templates(count:)`, with a new stable versioned ID for changed
geometry. Do not reuse retired IDs for a different arrangement. Existing drafts
with missing, duplicate or retired assignments resolve to a valid current layout.
The count/ratio matrix tests verify coverage, bounds and nonoverlap. Both canvas
and thumbnails use `CollagePreview`; decoded upright images share a bounded
cache, and missing disk thumbnails regenerate through DraftStore's ImageIO path.

Debug previews cover two portraits, three distinct aspect ratios, and six mixed
fixtures in a narrow German story workspace, using deterministic identities and
circle/edge markers. These generated inputs are separate from production drafts.
The UI restoration test imports through the deterministic picker and production
store, selects an arrangement, changes ratio, rotates and reopens the draft.

## Photo editing and style (Phase 4)

Tap a frame to select it, then use Photos to pan, zoom, reset, replace or swap.
The accent outline and checkmark are editor chrome. They are never included in
`CollageDraft.renderComposition`, the immutable Phase 5 render input (draft ID,
ratio, fixed sRGB background, style, upright assets, normalized frames and crops).
Use `CollageStyle.rect(_:in:)` and `cornerRadius(in:canvas:)` for export clipping.
Reset Crop affects only the selected photo; Style affects the whole document.
Selection survives panel changes and rotation, and resolves to an existing asset
when an import/removal invalidates its identity. Native Back remains available.

`PhotoCrop` stores an upright source focal point in 0...1 and a zoom multiplier
relative to aspect fill (1...6). `manual` distinguishes manual edits from the
centered default for the future Vision phase. The visible source rectangle is
clamped after each edit, zoom, ratio, style or assignment change. Drag translation
is converted from the current frame's display size using the crop captured at
gesture start. Directional buttons and a Zoom stepper provide non-gesture input.
Reset uses the known suggested focal point (centered while pending) and 1× zoom. Swapping carries the crop with
the stable asset ID and clamps it for the destination shape. Choosing the original
swap target or Cancel swap clears the pending operation without a document edit.

Style lengths use thousandths of canvas width: spacing 0...80, margin 0...80,
radius 0...100, all defaulting to zero. A shared internal edge receives half the
gap from each cell; canvas edges receive no gap inset. Outer margin is independent
of gap. These bounds keep all current templates usable at all three ratios;
the effective radius is capped at half the smaller cell dimension. Background
choices have fixed sRGB values and default to ivory. Appearance affects only the
workspace. Optional schema-1 crop/style fields supply defaults for Phase 3 drafts;
partial/unsupported style values are sanitized without dropping valid photos.

Replacement accepts exactly one Photos result even at six-photo capacity.
The existing asset and crop remain published until new bytes have been copied,
validated and committed atomically under a new identity. Cancellation or invalid
input keeps the original document; the error explains that the prior crop remains.
Successful replacement keeps the slot, template and style and starts a centered
crop. Cleanup follows manifest publication and removes only the old draft-owned
copy. External originals and copies owned by other drafts are untouched.

Gesture/slider updates change in-memory state without disk writes or new image
decodes per event. Completed edits enter an ordered save chain; tool changes,
backgrounding and leaving the editor also flush edits. Save completion never
replaces visible editor state. Failures keep the current values and display an
unsaved-state message with Save changes. Asset mutations wait for pending saves.

For a reproducible editing check, import three images through the Debug picker,
choose Large photo on top, zoom and move the main photo upward with the buttons,
then reset it. Swap the detail photos by tapping; cancel once first. Set spacing,
margin, radius and Ocean background, leave and reopen in dark appearance. Confirm
that the crop controls and saved style values agree. Repeat with German, maximum
accessibility text, a small iPhone and a narrow iPad mini window. Verify VoiceOver
reads ordinal frame names, slider values and all directional/stepper actions.
At capacity, cancel a Photos replacement before choosing a valid JPEG; also try
invalid data and confirm that the old crop remains usable. Simulator tests use
local generated data; real Photos/provider checks and legacy drive compatibility remain manual.

## Save to Photos (Phase 5)

From the editor toolbar choose **Save to Photos / In Fotos sichern**, choose JPEG
or PNG, then confirm. Cancel returns to the same composition. The save sheet
shows access, rendering and writing progress; Close and dismissal remain disabled
while that request runs. Success appears only after the Photos change completes.
Close the sheet to continue editing or deliberately save another version. Empty
drafts and active imports cannot start an export. A single imported photo can.

| Canvas ratio | JPEG and PNG dimensions |
| --- | --- |
| 1:1 | 1080 × 1080 pixels |
| 4:5 | 1080 × 1350 pixels |
| 9:16 | 1080 × 1920 pixels |

JPEG quality is **0.90**. Both formats use an opaque sRGB canvas filled with the
chosen document background; device scale, appearance, viewport, selected frame
and active tool are absent from the render boundary. ImageIO converts each
original's embedded color profile into the sRGB context and normalizes EXIF
orientation once while decoding. New resources contain no copied source EXIF or
GPS dictionaries. No library read permission is requested to inspect the result.

The exact path is `CollageDraft.renderComposition` →
`DraftStore.exportSources` → `CollageRenderer.encode` →
`SystemPhotosWriter.write`. The controller captures current in-memory values
synchronously, including a slider edit whose manifest write is pending. The
store creates private hard links (copy fallback) to all app-owned originals in a
unique temporary folder, serialized with replacement and deletion. These survive
subsequent draft closure or source removal. A missing original fails with guidance
to replace that photo. The links are released after authorization failure,
render failure or the completed Photos write. The encoded resource is in memory;
there is no temporary output image file. Temporary folders left by process
termination reside in the system temporary directory.

Rendering runs in a detached task with only one orientation-aware downsampled
source bitmap live at a time. Decode size accounts for target frame size and crop
zoom. A source that would require more than 32 million decoded pixels fails with
render guidance rather than silently lowering resolution or allocating without
bounds. Canvas size and each frame's decode are independent of display scale.
The renderer uses the same `CollageStyle.rect`, `cornerRadius` and
`PhotoCrop.visibleRect` calculations as the interactive preview.

`ExportController` claims a request before suspension and rejects repeated saves
until it reaches a terminal state. `PhotosWriting` is the injectable add-only
boundary. Actual authorization status is checked on each request; only
`notDetermined` requests access. Denial offers Settings and an explicit retry;
restriction explains the device limitation. A failed/uncertain library change
never automatically retries. The draft remains editable on every failure.
The English/German purpose string is in `Resources/InfoPlist.xcstrings`, under
`NSPhotoLibraryAddUsageDescription`; both build configurations also provide an
English generated-Info.plist fallback. No broad Photos usage description is added.

Run the renderer and controller checks independently:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test \
  -project src/TravelFrames.xcodeproj -scheme TravelFrames \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=latest' \
  -only-testing:TravelFramesTests/CollageExportTests CODE_SIGNING_ALLOWED=NO
```

The worked 1080 × 1350 reference uses `three.top.v1`, import-order assignment,
margin `30/1.08`, spacing `12/1.08` and a white background. Lower columns span
[30,534) and [546,1050); x=540 is background. Independent interior samples cover
order, both seams, outer margin, exposed rounded corners and isolated crop edits
in both encodings. Asymmetric corner/stripe/landmark sources check manual crop
and tagged rotation. An odd-width geometry case checks shared edges separately
from the supported product dimensions. Other tests cover exact encoded types,
all output sizes, source deletion during a pinned snapshot, latest unsaved crop,
HEIC/JPEG mixed imports, reopen after provider removal, authorization, single
flight, cleanup, failures and deliberate retry. UI tests use Debug-only controlled
writers, without personal Photos access. The launch flag
`--ui-testing-export=saved|denied|restricted|failed|progress` additionally requires
`--ui-testing`. Export sheet previews cover ready, progress and terminal states.

### Physical acceptance procedure

1. Import three local Photos images and choose Large photo on top in 4:5. Set
   a visible gap, margin, radius and an off-center crop. Leave the editor and quit.
   Separately repeat reopening with an existing mixed-origin legacy draft and its
   original drive absent; new imports never use external media.
2. Enable airplane mode, reopen the draft and save JPEG; on first use, inspect
   the localized add-only prompt. Confirm exactly one new Photos item and compare
   its crop, order, seams and background to the editor. Inspect 1080 × 1350 pixel
   dimensions and the resource's real JPEG type using a separately controlled
   device-side workflow. Repeat deliberately with PNG.
3. In an isolated authorization setup, deny access. Verify an editable draft,
   Settings guidance and no new item. Grant add access, explicitly retry and
   confirm one asset. Exercise device restriction where available.
4. Try an unavailable original and a controlled write failure; keep the draft
   open, inspect temporary cleanup, fix the cause and explicitly retry. Do not
   infer a real Photos write from a test-writer success or encoded image alone.

Simulator tests establish rendering and controlled flow behavior. They do not
establish real peripheral behavior, physical-device Photos encoding or first-use
system prompt presentation. Record those observations in `docs/Verification.md`.

## Smart Crop (Phase 6)

Newly imported local photos receive a centered crop immediately. The editor and
export remain available during analysis. `Services/SmartCrop.swift` uses Vision
face rectangles first, then attention-based saliency. The largest rectangle with
confidence at least 0.5 wins; equal areas prefer the topmost, then leftmost box.
No face recognition, identity storage, network request or additional permission
is involved. Empty, unsupported and failed analysis is an ordinary centered
fallback and never an import error.

ImageIO decodes an upright thumbnail with a maximum edge of 1600 pixels from the
app-owned original, applying EXIF rotations and mirrors once. Vision receives
those pixels with `.up`. Its bottom-left box `(x,y,w,h)` becomes top-left
`(x,1-y-h,w,h)`. Subject bounds remain normalized to the full upright source;
thumbnail pixels never become document crop coordinates. The serial shared
`VisionCropAnalyzer` actor bounds decoding and inference to one source at a time,
away from the main actor. Simulators explicitly use supported CPU compute devices
because GPU/ANE inference support varies across hosts and runtimes.

The crop uses default aspect-fill scale, without extra zoom. Each axis chooses
the nearest centered window that contains the complete subject interval. If the
interval is wider than the window, it centers that interval, then clamps to image
edges. The nearest-centered rule also resolves multiple equally useful windows.
Preview and export use the same committed `PhotoCrop.visibleRect` value.

`DraftSession` serializes requests and checks the active draft, request generation
and complete immutable asset identity after every suspension. Closing/deleting a
draft or starting an asset mutation cancels the session task and invalidates its
generation. An already running synchronous Vision call may finish, but cannot
commit after cancellation. Replacement receives a new asset ID. Swaps, ratio,
layout and style edits remap cached subject bounds using the current frame, not
request-time dimensions. The cache belongs only to the open session. Established
crops stay stable on reopening; no durable observation collection is needed.

Schema 1 extends each crop with `analysisPending` and optional `smartX/smartY`.
The effective x/y/zoom and manual flag remain authoritative. An explicit crop
without the new marker is considered established and is never analyzed on load,
including older non-centered crops with an ambiguous manual flag. Missing crops
are eligible. Completed automatic crops persist their default focal point and
stop requesting analysis. Pan, pinch, slider and directional commands claim
manual ownership even if their result equals the centered crop. Active gesture
assets are excluded from automatic remapping. Late evidence cannot change any
field of an owned manual crop. Reset restores the known smart default at 1×;
while analysis is pending it centers immediately and remains eligible. A cached
late observation can supply the default when Reset is explicitly invoked. An old
crop with no known smart default resets to center without starting analysis.

Export captures the immutable composition synchronously when saving begins;
subsequent analysis cannot change that snapshot. Save failure uses the existing
unsaved-edit recovery. Analysis itself has no user-facing failure alert.

### Reproduce and hand off to Phase 7

Run the complete commands above. `SmartCropTests` uses continuations, rather than
sleeps, to hold a request until manual editing, replacement or closure. It also
covers empty/error evidence, legacy eligibility, swap/ratio remapping and reset.
`CollageExportTests.testControlledSmartSubjectReachesExportAtUpperRight` verifies
the supplied `(0.70,0.64,0.20,0.24)` Vision box via independent output pixels.
`testRealVisionPortraitOrientationAndExportContainment` runs the production
adapter on the test-only public-domain NASA portrait and on equivalent rotated
and mirrored encodings. `testRealVisionSubjectlessLandscapeKeepsCenteredUsableCrop`
also runs the production adapter on a generated uniform landscape and verifies
centered framing, export and subsequent manual editing. Detection assertions
are behavioral and tolerant.
Fixture provenance is in `tests/TravelFramesTests/Fixtures/README.md`.

Xcode previews named **Smart Crop · before**, **suggested**, and **manual override**
use an anonymous drawn portrait and controlled subject bounds. They are separate
from production imports and do not establish real Vision detection or performance.

For physical acceptance on iPad mini, record the device, OS and build. In airplane
mode, import a local off-center portrait and a landscape with no clear subject.
Verify containment where feasible, centered fallback otherwise, and exported
framing. Import six local photos and immediately pan one while analysis runs;
verify responsive editing, then close/relaunch and verify the exact manual crop.
Record observed responsiveness or a profiler trace without inferring physical
performance from simulator duration. Use the NASA fixture or a developer-owned
portrait; keep private photos out of logs. Repeat reset during pending analysis,
replacement, swap and closure. The Phase 7 sample is a three-photo `three.top.v1`
composition in Story ratio with the portrait manually zoomed to 2×, saved and
reopened; the ownership marker and export must retain that framing.

## Phase 7 release verification

- [ ] Signed hardware build: Photos → edit → Photos in airplane mode with local selections.
- [ ] Real add-only first-use/denial/retry and exactly one saved resource per explicit save.
- [ ] Legacy Files-origin draft reopens, edits and exports with its drive absent.
- [ ] iPad mini/narrow window, German/accessibility text, VoiceOver focus and reduced transparency/contrast.
- [ ] Live appearance changes preserve document/crop/selection, About and pending save.
- [ ] Fresh-install native launch transition; Home Screen Default/Dark/Clear Light/Clear Dark against wallpapers.
- [ ] Hardware mail-handler rejection/copy fallback; verify actual version/build in release About.
- [ ] Capture actual release screens; TestFlight/App Store upload stays developer-controlled.

Simulator and native icon-renderer evidence is recorded separately in Verification.md.

## Native editor controls and custom colors

The tool chooser uses a native segmented picker, with a native menu at accessibility
text sizes. Style values are shown as percentages of canvas width. Spacing and outer
margin share the same 0–8% range and 0.1% increments (internally 0–80 thousandths).
The radius uses 0–10%, clamped by each frame's geometry.

Canvas background supports an opaque native ColorPicker and explicit six-digit HEX
input, with optional `#`. Invalid input leaves the document unchanged. The four
original colors remain as presets and retain their exact original sRGB values and
serialized names. Custom colors persist as canonical `#RRGGBB` strings in the existing
background field. Preview and both export formats read the same fixed sRGB document
color; interface appearance never changes it. Color-picker drags debounce persistence,
while HEX submission and preset choices save immediately.
