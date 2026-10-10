#!/bin/zsh
# Builds Nex's WidgetKit extension (widgets + Control Center control) with swiftc.
# Usage: Tools/build-widgets.sh [outdir]   -> prints nothing; leaves outdir/NexWidgets.appex
# Skips (exit 0, no appex) when the macOS 26 SDK / WidgetKit is unavailable.
set -euo pipefail
cd "${0:A:h}/.."
OUT="${1:-build/widgets}"
APPEX="$OUT/NexWidgets.appex"
BUNDLE_ID="${NEX_BUNDLE_ID:-com.nex.app}.widgets"
rm -rf "$APPEX"; mkdir -p "$APPEX/Contents/MacOS"
SDK="$(xcrun --sdk macosx --show-sdk-path 2>/dev/null)" || { echo "  widgets skipped: no SDK"; exit 0; }
[[ -d "$SDK/System/Library/Frameworks/WidgetKit.framework" ]] || { echo "  widgets skipped: no WidgetKit"; exit 0; }
swiftc -O -parse-as-library -application-extension -target arm64-apple-macosx26.0 -sdk "$SDK" \
    -module-name NexWidgets Sources/Widgets/*.swift \
    -Xlinker -e -Xlinker _NSExtensionMain \
    -Xlinker -rpath -Xlinker @executable_path/../../../../Frameworks \
    -o "$APPEX/Contents/MacOS/NexWidgets" || { echo "  widgets skipped: compile failed"; rm -rf "$APPEX"; exit 0; }
cat > "$APPEX/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
	<key>CFBundleDevelopmentRegion</key><string>en</string>
	<key>CFBundleExecutable</key><string>NexWidgets</string>
	<key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
	<key>CFBundleName</key><string>Nex Widgets</string>
	<key>CFBundleDisplayName</key><string>Nex</string>
	<key>CFBundlePackageType</key><string>XPC!</string>
	<key>CFBundleShortVersionString</key><string>1.0</string>
	<key>CFBundleVersion</key><string>1</string>
	<key>LSMinimumSystemVersion</key><string>26.0</string>
	<key>NSExtension</key><dict>
		<key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string>
	</dict>
</dict></plist>
PL
# Ad-hoc here; build.sh re-signs with the real identity. Entitlements are required (sandbox).
codesign --force --sign - --entitlements Tools/widgets.entitlements "$APPEX"
echo "$APPEX"
