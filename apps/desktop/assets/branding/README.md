# VoiceTrace Brand & App Icon Assets

This folder is the approved, reusable VoiceTrace brand asset project.

## Brand geometry — keep unchanged

The approved symbol is based on the selected reference artwork:
- a headphone arch and left ear cup;
- exactly four vertical waveform bars (one short, two taller and one medium);
- a document/text panel to the right;
- three horizontal text lines inside the document;
- the document's upper and lower edges are intentionally offset;
- the headphone arch joins the document area around its upper-left/middle region.

Do not redraw, simplify, re-space, or replace this geometry without approval.

## Brand language and colors

The brand descriptor is English:
`RECORD • TRANSCRIBE • SEARCH • ARCHIVE`

Core colors:
- Cyan: `#00E5FF`
- Blue: `#168BFF`
- Violet: `#642BFF`
- Magenta: `#D946EF`
- Dark navy background: `#071426`
- Navy foreground: `#0B2545`

## Folder structure

```text
VoiceTrace_Logo_Project/
├── README.md
├── brand/
│   ├── source/
│   │   ├── svg/                 # Original editable SVG source files
│   │   └── reference/           # Approved reference image
│   ├── logos/
│   │   ├── svg/                 # Horizontal and stacked wordmarks
│   │   └── png/                 # Rendered logo previews/exports
│   └── symbol/
│       ├── svg/                 # Standalone symbol, no wordmark
│       └── png/                 # Transparent PNG exports
├── app-icons/
│   ├── android/
│   │   ├── adaptive/            # Foreground/background layers
│   │   └── legacy/              # mdpi through xxxhdpi PNGs
│   ├── ios/                     # 1024px App Store source
│   ├── windows/                 # Multi-resolution ICO
│   ├── linux/hicolor/           # Standard hicolor PNG sizes
│   ├── macos/                   # ICNS and .iconset source PNGs
│   └── web/                     # PWA icons and manifest
└── scripts/                     # Re-generation helper scripts
```

## Platform usage

### Android
- `android/adaptive/foreground.png` and `background.png` are the two adaptive icon layers.
- `android/legacy/` contains launcher PNGs at 48, 72, 96, 144 and 192 px.
- For a modern Android project, use the adaptive layers in the Android resource XML and retain legacy PNGs only where needed.

### iOS
- Use `ios/AppIcon-1024.png` as the source image in the Xcode asset catalog.
- Xcode may generate the required device-specific renditions. Keep the supplied 1024px master.

### Windows
- Use `windows/VoiceTrace.ico` for executable/window icon integration.

### Linux
- Install the PNGs under the corresponding `hicolor/<size>x<size>/apps/` icon theme locations, or copy them into the application package according to the desktop environment packaging format.

### macOS
- `macos/VoiceTrace.icns` is provided, along with a `VoiceTrace.iconset/` folder of source PNGs.
- If you need to regenerate the ICNS on macOS, run:
  `iconutil -c icns VoiceTrace.iconset -o VoiceTrace.icns`

### Web / PWA
- Use `web/site.webmanifest` and the 192px/512px icons.

## SVG as source of truth

Use SVG masters for scalable brand marks and wordmarks. Use the generated PNG/ICO/ICNS files for platform launcher/app icon slots that require raster assets. Do not rely on runtime SVG downscaling for every platform. If the logo changes, regenerate all derived assets from the approved SVG master and visually check small sizes (especially 16px and 24px).

## Regeneration

The PNGs in this package are generated from the SVG source files or from the approved app-icon composition. The `scripts/` folder is reserved for project-specific generation scripts. The source artwork remains the authority; never edit individual exports as the only copy of a change.
