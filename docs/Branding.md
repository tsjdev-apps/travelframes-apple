# TravelFrames artwork and launch

Original vector artwork uses one wide landscape frame over two detail frames,
with open interiors and generous gaps. It shares the existing warm accent with
the editor. No external artwork, symbol glyphs or production photo fixtures are used.

- `src/TravelFrames/AppIcon.icon` is the layered native Icon Composer document.
- `AppIcon.icon/Assets/Frames.svg` is editable closed-path geometry. The open
  frame interiors survive native dark recoloring; no opaque foreground plate
  is required for Clear mode.
- `Resources/Assets.xcassets/BrandMark.imageset` contains separate light/dark
  reusable vectors for overview, About and launch.
- `Resources/LaunchScreen.storyboard` is a native centered 128-point mark on
  the same adaptive Workspace surface as overview. It contains no runtime
  view, timer, progress or copy. There is no second splash or startup delay.
- `scripts/generate_brand_assets.py` regenerates the vectors and icon document.
  Preserve intentional manual Icon Composer changes before running it.

Both Debug and Release select `AppIcon` and `LaunchScreen`. The storyboard and
icon are members of the application resource build. The app retains Swift 6,
iOS/iPadOS 26+, the TravelFrames shared scheme and `de.tsjdev-apps.travelframes`.
The bundle now declares marketing version 1.0/build 1 for runtime About metadata;
the developer should choose release numbers before distribution.

## Native previews

These four images come from Xcode 27.2's bundled Icon Composer renderer with
`--design-generation 26`. They are review exports, never primary app resources.
The same three-part silhouette remains readable without its accent. Native Clear
previews show the material against the renderer backdrop; hardware wallpaper and
Home Screen review remains a separate release check.

| Default / Light | Dark |
| --- | --- |
| ![Default](branding/AppIcon-Default.png) | ![Dark](branding/AppIcon-Dark.png) |

| Clear Light | Clear Dark |
| --- | --- |
| ![Clear Light](branding/AppIcon-ClearLight.png) | ![Clear Dark](branding/AppIcon-ClearDark.png) |

Regenerate previews using absolute input/output paths:

```sh
'/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool' \
  "$PWD/src/TravelFrames/AppIcon.icon" --export-image \
  --output-file "$PWD/docs/branding/AppIcon-Default.png" \
  --platform iOS --rendition Default --width 512 --height 512 --scale 1 \
  --design-generation 26
```

Repeat with `Dark`, `ClearLight` and `ClearDark`. Open the `.icon` document in
Icon Composer to adjust materials or preview over wallpapers. Icon appearance
belongs to the OS; the app adds no icon or appearance preference.

If development shows a cached launch snapshot, verify a fresh simulator install
before changing assets. Production drafts should never be cleared for visual QA.
See [verification](Verification.md) for observed build/test evidence and remaining
hardware, minimum-runtime, launch-transition and accessibility checks.

Primary implementation references: Apple's [native launch screen configuration](https://developer.apple.com/documentation/xcode/specifying-your-apps-launch-screen),
[Icon Composer integration](https://developer.apple.com/documentation/xcode/creating-your-app-icon-using-icon-composer),
and [SwiftUI presentation sizing](https://developer.apple.com/documentation/swiftui/presentationsizing).
