<img src="tools/claude-extension/icon.png" width="128" alt="The tbird icon: a squawking beak">

# tbird

A native macOS writing environment that pairs a full-featured rich text editor with equally capable voice controls, designed for people who find typing difficult.

## Getting started

Requires macOS 27.3 or later and Xcode 27.3 or later. Open `tbird.xcodeproj` in Xcode and press Run, or use the command line.

Build the app:

```bash
xcodebuild -project tbird.xcodeproj -scheme tbird -configuration Release -destination 'platform=macOS,arch=arm64' -derivedDataPath build build
```

Run it:

```bash
open build/Build/Products/Release/tbird.app
```

Run all module tests:

```bash
swift test --package-path TbirdKit
```
