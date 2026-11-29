# TravelFrames

A native, offline collage app for iPhone and iPad (iOS/iPadOS 26+).

Create a collage from up to six photos, choose a layout, adjust framing and style,
and save one JPEG or PNG to Photos. Smart Crop provides an offline starting point;
manual crops remain yours. Recent drafts retain full-resolution app-owned copies.
The English/German interface follows system appearance and adapts to iPhone and iPad.

All new imports, replacements and retries use the system Photos picker. Older drafts
with Files-origin photos remain editable and exportable offline; new Files, USB and
SD-card imports are retired. About contains developer contacts and runtime version
information. The native launch screen and layered app icon share editable artwork.

Open `src/TravelFrames.xcodeproj` in Xcode 26 or later and select the shared
**TravelFrames** scheme. No third-party dependencies are required.

Pull requests run both test targets on an iPhone 17 simulator using a direct
`xcodebuild test` command, following the Image Sortr pipeline. Run
`bash scripts/test.sh iPhone` and `bash scripts/test.sh iPad` for additional local
bundle-identifier and device checks. See
[Development](docs/Development.md) for destinations, verification and the
current handoff. Commits, pushes and pull requests are initiated by the developer.

See [verification evidence](docs/Verification.md) and [artwork sources](docs/Branding.md).
