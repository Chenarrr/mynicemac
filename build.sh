#!/bin/zsh

# Builds Nex, assembles the .app bundle, signs it and (with --install)
# installs it into /Applications.
#
# The bundle is staged in a temporary directory outside ~/Documents: folders synced
# by File Provider gain xattrs (com.apple.provenance etc.) that invalidate codesign.
set -euo pipefail
cd "$(dirname "$0")"

# Build output lives in build.noindex: Spotlight never indexes a folder with
# that suffix, so built copies of the app never show up in search beside the
# installed one. `build` stays as a link to it for every path below.
if [[ ! -L build ]]; then
    [[ -d build ]] && mv build build.noindex
    mkdir -p build.noindex
    ln -s build.noindex build
fi

# The icon catalog and the bundle are staged in temp dirs; sweep both however
# the script ends.
ICON_TMP=""
STAGE_TMP=""

cleanup() {
    [[ -n "$ICON_TMP" ]] && rm -rf "$ICON_TMP"
    [[ -n "$STAGE_TMP" ]] && rm -rf "$STAGE_TMP"
    return 0
}
trap cleanup EXIT
# zsh runs the EXIT trap when the script is hung up, but not when it is
# interrupted or terminated; route those through exit so a Ctrl-C partway
# into the build sweeps like any other ending.
trap 'exit 1' INT TERM HUP

# Flags: --dev builds the local-only "Nex (Developer)" variant (its own
# bundle id, so it coexists with the official app); --install puts it in /Applications.
DEV=0
INSTALL=0
TEST=0
UNIVERSAL=0
CLEAN=0
for arg in "$@"; do
    case "$arg" in
        --dev)     DEV=1 ;;
        --install) INSTALL=1 ;;
        --test)    TEST=1 ;;
        --universal) UNIVERSAL=1 ;;   # arm64 + x86_64 (release builds)
        --clean)   CLEAN=1 ;;         # start from nothing instead of building on the last run
    esac
done

if (( DEV )); then
    APP_NAME="Nex (Developer)"
    EXECUTABLE="NexDeveloper"
    APP_BUNDLE_ID="com.nex.app.dev"
    BUILD_VARIANT_FLAGS=(-D NEX_DEVELOPMENT)
    APP_OPTIMIZATION_FLAGS=(-Onone)
    BUILD_CONFIGURATION="debug"
else
    APP_NAME="Nex"
    EXECUTABLE="Nex"
    APP_BUNDLE_ID="com.nex.app"
    BUILD_VARIANT_FLAGS=()
    APP_OPTIMIZATION_FLAGS=(-O)
    BUILD_CONFIGURATION="release"
fi
FAN_HELPER_ID="$APP_BUNDLE_ID.fan-control"
BATTERY_TOOL="nex-battery"
BATTERY_TOOL_ID="$APP_BUNDLE_ID.battery"
# Now Playing is read through /usr/bin/perl loading this library; see
# Sources/NowPlayingAdapter. Staged under Contents/Frameworks, signed on its own.
NOW_PLAYING_ADAPTER_ID="$APP_BUNDLE_ID.now-playing"
NOW_PLAYING_ADAPTER="libNexNowPlaying.dylib"
TARGET="arm64-apple-macosx14.0"
ENTITLEMENTS="Resources/Nex.entitlements"
LEGACY_IDENTITY="Nex Signing"

developer_id_identity() {
    security find-identity -v -p codesigning 2>/dev/null \
        | grep 'Developer ID Application' \
        | head -1 \
        | sed -E 's/.*"(.*)".*/\1/' || true
}

# A find-identity listing also names certificates codesign then rejects (an
# expired one fails the build with errSecInternalComponent), and -v excludes
# every self-signed one; ask codesign itself with a throwaway copy of /bin/echo.
legacy_identity_installed() {
    local probe signed=1
    # A locked keychain still lists its identities but cannot sign with them,
    # and this one is locked after every reboot; unlock it before asking.
    security unlock-keychain -p nex-signing \
        "$HOME/Library/Keychains/nex-signing.keychain-db" 2>/dev/null || true
    probe="$(mktemp)"
    cp /bin/echo "$probe"
    /usr/bin/codesign --force --strip-disallowed-xattrs --sign "$LEGACY_IDENTITY" "$probe" \
        >/dev/null 2>&1 && signed=0
    rm -f "$probe"
    return $signed
}

# Any build that lands in /Applications needs a stable signature, not just the
# Developer one: macOS ties Accessibility and Screen Recording grants to the
# exact binary hash, so an ad-hoc rebuild orphans them while System Settings
# keeps showing them as granted, and no new prompt ever appears. A plain
# --install strands them under the released bundle id, on the app the user
# actually relies on. When no identity is installed, create the stable local one
# up front instead of falling through to ad-hoc — setup-signing.sh is free,
# offline and idempotent. Gating on the install rather than the variant keeps
# this off CI, where neither ci.yml nor release.yml passes --install.
if (( DEV || INSTALL )) && [[ -z "$(developer_id_identity)" ]] \
    && ! legacy_identity_installed; then
    echo "▸ No signing identity installed; creating the stable local one…"
    if ! ./Tools/setup-signing.sh; then
        echo "  ⚠ Tools/setup-signing.sh failed; signing ad-hoc instead." >&2
        echo "    Accessibility and Screen Recording grants will not survive rebuilds:" >&2
        echo "    System Settings will show them as granted while the app is not trusted." >&2
        echo "    After fixing the identity, clear the stale grant once with:" >&2
        echo "      tccutil reset Accessibility $APP_BUNDLE_ID" >&2
    fi
fi

codesign_with_timestamp_retry() {
    local attempt
    for attempt in 1 2 3; do
        if /usr/bin/codesign "$@"; then
            return 0
        fi
        if (( attempt < 3 )); then
            echo "  Developer ID signing failed; retrying ($((attempt + 1))/3)"
            sleep "$attempt"
        fi
    done
    return 1
}

write_swift_output_file_map() {
    local output_file="$1"
    local object_dir="$2"
    shift 2
    local source artifact

    {
        print -r -- "{"
        print -r -- "  \"\": {"
        print -r -- "    \"swift-dependencies\": \"$object_dir/master.swiftdeps\""
        print -r -- "  }"
        for source in "$@"; do
            artifact="${source//\//__}"
            artifact="${artifact%.swift}"
            print -r -- ","
            print -r -- "  \"$source\": {"
            print -r -- "    \"object\": \"$object_dir/$artifact.o\","
            print -r -- "    \"swift-dependencies\": \"$object_dir/$artifact.swiftdeps\""
            print -r -- "  }"
        done
        print -r -- "}"
    } > "$output_file"
}

# Release builds: one object + one const-values file per source, so the App
# Intents metadata step sees every file, and dependency records so the next
# build recompiles only what changed. A single shared -emit-const-values-path
# is overwritten by the parallel jobs and ends up empty.
write_swift_const_values_map() {
    local output_file="$1"
    local object_dir="$2"
    shift 2
    local source artifact

    {
        print -r -- "{"
        print -rn -- "  \"\": {\"swift-dependencies\": \"$object_dir/master.swiftdeps\"}"
        for source in "$@"; do
            artifact="${source//\//__}"
            artifact="${artifact%.swift}"
            print -r -- ","
            print -rn -- "  \"$source\": {\"object\": \"$object_dir/$artifact.o\", \"const-values\": \"$object_dir/$artifact.swiftconstvalues\", \"swift-dependencies\": \"$object_dir/$artifact.swiftdeps\"}"
        done
        print -r -- ""
        print -r -- "}"
    } > "$output_file"
}

finalize_installed_bundle_after_child() {
    local bundle="$1"
    local helper="$bundle/Contents/Library/LaunchServices/$FAN_HELPER_ID"
    local adapter="$bundle/Contents/Frameworks/$NOW_PLAYING_ADAPTER"
    local battery="$bundle/Contents/Frameworks/$BATTERY_TOOL"
    local nexpad="$bundle/Contents/Helpers/Nexpad.app"
    local devid
    devid="$(developer_id_identity)"

    echo "▸ Finalizing installed signature…"
    sleep 3
    if [[ -n "$devid" ]]; then
        [[ -d "$nexpad" ]] && codesign_with_timestamp_retry --force --deep --strip-disallowed-xattrs \
            --timestamp --sign "$devid" "$nexpad"
        [[ -f "$helper" ]] && codesign_with_timestamp_retry --force --strip-disallowed-xattrs \
            --options runtime --timestamp --identifier "$FAN_HELPER_ID" --sign "$devid" "$helper"
        [[ -f "$adapter" ]] && codesign_with_timestamp_retry --force --strip-disallowed-xattrs \
            --options runtime --timestamp --identifier "$NOW_PLAYING_ADAPTER_ID" --sign "$devid" "$adapter"
        [[ -f "$battery" ]] && codesign_with_timestamp_retry --force --strip-disallowed-xattrs \
            --options runtime --timestamp --identifier "$BATTERY_TOOL_ID" --sign "$devid" "$battery"
        codesign_with_timestamp_retry --force --strip-disallowed-xattrs --options runtime --timestamp \
            --entitlements "$ENTITLEMENTS" --sign "$devid" "$bundle"
    elif legacy_identity_installed; then
        [[ -d "$nexpad" ]] && /usr/bin/codesign --force --deep --strip-disallowed-xattrs \
            --sign "$LEGACY_IDENTITY" "$nexpad"
        [[ -f "$helper" ]] && /usr/bin/codesign --force --strip-disallowed-xattrs \
            --identifier "$FAN_HELPER_ID" --sign "$LEGACY_IDENTITY" "$helper"
        [[ -f "$adapter" ]] && /usr/bin/codesign --force --strip-disallowed-xattrs \
            --identifier "$NOW_PLAYING_ADAPTER_ID" --sign "$LEGACY_IDENTITY" "$adapter"
        [[ -f "$battery" ]] && /usr/bin/codesign --force --strip-disallowed-xattrs \
            --identifier "$BATTERY_TOOL_ID" --sign "$LEGACY_IDENTITY" "$battery"
        /usr/bin/codesign --force --strip-disallowed-xattrs --sign "$LEGACY_IDENTITY" "$bundle"
    else
        [[ -d "$nexpad" ]] && /usr/bin/codesign --force --deep --strip-disallowed-xattrs --sign - "$nexpad"
        [[ -f "$helper" ]] && /usr/bin/codesign --force --strip-disallowed-xattrs \
            --identifier "$FAN_HELPER_ID" --sign - "$helper"
        [[ -f "$adapter" ]] && /usr/bin/codesign --force --strip-disallowed-xattrs \
            --identifier "$NOW_PLAYING_ADAPTER_ID" --sign - "$adapter"
        [[ -f "$battery" ]] && /usr/bin/codesign --force --strip-disallowed-xattrs \
            --identifier "$BATTERY_TOOL_ID" --sign - "$battery"
        /usr/bin/codesign --force --strip-disallowed-xattrs --sign - "$bundle"
    fi
    [[ -f "$helper" ]] && /usr/bin/codesign --verify --strict "$helper"
    [[ -f "$adapter" ]] && /usr/bin/codesign --verify --strict "$adapter"
    /usr/bin/codesign --verify --deep --strict "$bundle"
    echo "✓ Signature ready: $bundle"
}

if (( INSTALL && ! TEST )) && [[ "${NEX_INSTALL_CHILD:-0}" != "1" ]]; then
    NEX_INSTALL_CHILD=1 "$0" "$@"
    child_status=$?
    if (( child_status != 0 )); then
        exit "$child_status"
    fi
    finalize_installed_bundle_after_child "/Applications/$APP_NAME.app"
    exit 0
fi

# Prefer the macOS 26 SDK when present: the 27 SDK turns SwiftUI property wrappers
# into macros (SwiftUIMacros plugin) that the Command Line Tools cannot load yet.
PINNED_SDK="/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk"
if [[ -n "${DEVELOPER_DIR:-}" ]]; then
    SDK="$(xcrun --show-sdk-path)"
elif [[ -d "$PINNED_SDK" ]]; then
    SDK="$PINNED_SDK"
else
    SDK="$(xcrun --show-sdk-path)"
fi
SDK_COMPAT_FLAGS=()
VM_STATISTICS_COMPAT_FLAGS=(-I Sources/VMStatisticsCompat)
HID_EVENT_SYSTEM_FLAGS=(-I Sources/HIDEventSystem)
if [[ "$SDK" == "$PINNED_SDK" ]]; then
    # Swift 6.4 can read the SDK 26 interfaces when given their compiler version.
    SDK_COMPAT_FLAGS=(-Xfrontend -interface-compiler-version -Xfrontend 6.3.2)
fi

# The defaults migrations under test need a real UserDefaults suite, and every
# suite leaves an empty plist in ~/Library/Preferences. The tests already clear
# the domains, but cfprefsd writes the emptied file back out around the time the
# process that owned it exits, so only a caller that outlives the run can remove
# them. `MetricsTests` keeps every suite name inside these two namespaces (a
# check in the test file holds it to that), which is what makes this sweep
# complete rather than a list to keep in step by hand.
discard_test_preferences() {
    local preferences="${1:-$HOME/Library/Preferences}" name attempt
    local survivors=0 quiet_passes=0
    # cfprefsd can recreate an emptied domain after the first removal. Require
    # two quiet checks, but keep a hard limit so persistent failures still fail CI.
    for attempt in {1..10}; do
        for name in "com.nex.tests."; do
            rm -f "$preferences"/$name*.plist(N)
        done
        rm -f "$preferences/metrics-tests.plist"
        sleep 0.2
        survivors=$(find "$preferences" -maxdepth 1 \
            \( -name "com.nex.tests.*.plist" \
               -o -name "metrics-tests.plist" \) 2>/dev/null | wc -l | tr -d ' ')
        if [[ "$survivors" == "0" ]]; then
            quiet_passes=$((quiet_passes + 1))
            if (( quiet_passes == 2 )); then return 0; fi
        else
            quiet_passes=0
        fi
    done
    echo "✗ test preferences did not settle in $preferences ($survivors remaining)" >&2
    return 1
}

# --test: compile and run the standalone unit tests (pure helpers only: metrics,
# Homebrew parsing, defaults, localization contracts; no app, no UI, no IOKit),
# then exit. Fast and deterministic; no XCTest needed.
if (( TEST )); then
    echo "▸ Building & running unit tests against $(basename "$SDK")…"
    mkdir -p build
    # The full app build below remains optimized and is the optimizer gate.
    # Unit assertions do not need optimization; avoiding it cuts most of the
    # test harness compile time without reducing the code the tests exercise.
    # The harness builds on its last run too: only what changed recompiles.
    TEST_SOURCES=(
        Sources/Nex/Support/RenderOnlyGuards.swift
        Sources/Nex/Services/Media/MediaSupport.swift
        Sources/Nex/Core/QuitProtectionSupport.swift
        Sources/Nex/Core/QuitProtectionStrings.swift
        Sources/Nex/Core/Defaults.swift
        Sources/Nex/UI/Kit/NexType.swift
        Sources/Nex/Core/FeatureCatalog.swift
        Sources/Nex/Core/FeaturePresets.swift
        Sources/Nex/Core/FeatureHubStrings.swift
        Sources/Nex/Core/ShortcutSettingsStrings.swift
        Sources/Nex/Core/SettingsBackupSupport.swift
        Sources/Nex/Core/BackupStrings.swift
        Sources/Nex/Core/SnippetStrings.swift
        Sources/Nex/Core/BrightnessStrings.swift
        Sources/Nex/Core/MediaImageStrings.swift
        Sources/Nex/Core/QuickToggleStrings.swift
        Sources/Nex/Core/ScreenshotStrings.swift
        Sources/Nex/Core/RecentCaptureStrings.swift
        Sources/Nex/Core/RecorderStrings.swift
        Sources/Nex/Core/RecorderShareStrings.swift
        Sources/Nex/Core/CameraPreviewStrings.swift
        Sources/Nex/Core/ScratchpadStrings.swift
        Sources/Nex/Core/FinderRenameStrings.swift
        Sources/Nex/Core/CommandBarStrings.swift
        Sources/Nex/Core/FeedbackStrings.swift
        Sources/Nex/Core/RadialMenuStrings.swift
        Sources/Nex/Core/MenuBarAppearanceStrings.swift
        Sources/Nex/Core/AppAppearance.swift
        Sources/Nex/Core/AppearanceStrings.swift
        Sources/Nex/Core/BatteryTimeStrings.swift
        Sources/Nex/Core/KeepAwakeStrings.swift
        Sources/Nex/Core/BluetoothSleepStrings.swift
        Sources/Nex/Core/PermissionGuideStrings.swift
        Sources/Nex/Core/FanControlStrings.swift
        Sources/Nex/Services/FanControl/FanControlSupport.swift
        Sources/Nex/Services/Snippets/TextSnippetSupport.swift
        Sources/Nex/Services/RadialMenu/RadialMenuSupport.swift
        Sources/Nex/Services/Agents/AgentHookSupport.swift
        Sources/Nex/Services/QuickTools/ScratchpadSupport.swift
        Sources/Nex/Services/QuickTools/ScratchpadStore.swift
        Sources/Nex/Services/KillProcess/KillProcessSupport.swift
        Sources/Nex/Services/Recorder/RecorderSupport.swift
        Sources/Nex/Services/Recorder/RecordingSharingSupport.swift
        Sources/Nex/Services/PrivateFileStore.swift
        Sources/Nex/Services/Recorder/RecorderTakeStore.swift
        Sources/Nex/Services/Recorder/RecorderPresetImageStore.swift
        Sources/Nex/Services/Recorder/RecorderMotion.swift
        Sources/Nex/Services/Recorder/RecorderPointerTrack.swift
        Sources/Nex/Services/Recorder/RecorderTypingTrack.swift
        Sources/Nex/Services/Recorder/RecorderTimeline.swift
        Sources/Nex/Services/Recorder/RecorderTextOverlay.swift
        Sources/Nex/Services/Recorder/RecorderImageOverlay.swift
        Sources/Nex/Services/Recorder/RecorderBlurRegion.swift
        Sources/Nex/Services/Recorder/RecorderEditDocument.swift
        Sources/Nex/Core/AppInfo.swift
        Sources/Nex/Core/GlobalShortcut.swift
        Sources/Nex/Core/SymbolicHotKeys.swift
        Sources/Nex/Services/SystemShortcutTakeoverSupport.swift
        Sources/Nex/Core/Localization.swift
        Sources/Nex/Core/Localizations/Strings+*.swift
        Sources/Nex/Core/FeatureStrings.swift
        Sources/Nex/Core/KillProcessStrings.swift
        Sources/Nex/Core/WhatsAppDownloadStrings.swift
        Sources/Nex/Core/WhatsAppOrganizerStrings.swift
        Sources/Nex/Core/ReleaseNotes.swift
        Sources/Nex/Core/URLCleaning.swift
        Sources/Nex/Services/GeneralPasteboardAccess.swift
        Sources/Nex/Services/Audio/MixerRoutingSupport.swift
        Sources/Nex/Services/Audio/MusicLaunchSupport.swift
        Sources/Nex/Services/Bluetooth/BluetoothSleepSupport.swift
        Sources/Nex/UI/MenuPanel/MixerPercentNativeTextField.swift
        Sources/Nex/Services/Audio/BoostLimiter.swift
        Sources/Nex/Services/Audio/MixerRender.swift
        Sources/Nex/Services/Audio/PreciseVolumeRollerSupport.swift
        Sources/Nex/Services/DockPreview/DockPreviewSupport.swift
        Sources/Nex/Services/Homebrew/HomebrewSupport.swift
        Sources/Nex/Services/AppUpdates/AppUpdatesSupport.swift
        Sources/Nex/Services/AppUpdates/AppUpdateFeedSupport.swift
        Sources/Nex/Core/AppUpdateStrings.swift
        Sources/Nex/Core/DiskImageInstallerStrings.swift
        Sources/Nex/Services/DiskImageInstaller/DiskImageInstallerSupport.swift
        Sources/Nex/Services/Clipboard/ClipboardHistorySupport.swift
        Sources/Nex/Services/Clipboard/ClipboardAutoClearSupport.swift
        Sources/Nex/Services/AutoQuit/AutoQuitSupport.swift
        Sources/Nex/Services/Shelf/ShelfSupport.swift
        Sources/Nex/Services/Finder/FinderRenameSupport.swift
        Sources/Nex/Services/Update/UpdateInstallerSupport.swift
        Sources/Nex/Services/Update/UpdateServiceSupport.swift
        Sources/Nex/Services/InstalledApps.swift
        Sources/Nex/Services/LaunchAtLoginSupport.swift
        Sources/Nex/UI/Settings/SettingsSearchSupport.swift
        Sources/Nex/UI/Settings/FeatureVisibilitySupport.swift
        Sources/Nex/App/MenuBarSpacingSupport.swift
        Sources/Nex/App/StatusItemAnchorSupport.swift
        Sources/Nex/Services/DockClick/DockClickSupport.swift
        Sources/Nex/Services/Finder/CutPasteProgressSupport.swift
        Sources/Nex/Services/Finder/CutPastePrivilegeSupport.swift
        Sources/Nex/Services/Finder/FinderPasteImageSupport.swift
        Sources/Nex/Services/MiddleClick/MiddleClickSupport.swift
        Sources/Nex/Services/MouseNavigation/MouseNavigationSupport.swift
        Sources/Nex/Services/MouseButtons/MouseButtonShortcutSupport.swift
        Sources/Nex/Services/MouseButtons/MouseSpacesGestureSupport.swift
        Sources/Nex/Services/MouseClickDebounce/MouseClickDebounceSupport.swift
        Sources/Nex/Services/MouseExceptions/MouseAppExceptionSupport.swift
        Sources/Nex/Services/MouseExceptions/MouseAppExceptions.swift
        Sources/Nex/Services/WindowServerSupport.swift
        Sources/Nex/Core/MouseButtonStrings.swift
        Sources/Nex/Core/MouseClickDebounceStrings.swift
        Sources/Nex/Core/MouseExceptionStrings.swift
        Sources/Nex/Core/ClipboardIgnoredAppsStrings.swift
        Sources/Nex/Core/WindowPreviewExclusionStrings.swift
        Sources/Nex/Core/DiskExclusionStrings.swift
        Sources/Nex/Core/SwitcherAppRulesStrings.swift
        Sources/Nex/Services/QuickTools/QuickToolsSupport.swift
        Sources/Nex/Services/CommandBar/CommandBarSupport.swift
        Sources/Nex/Services/CommandBar/CommandBarPreferences.swift
        Sources/Nex/Services/CommandBar/CommandBarMath.swift
        Sources/Nex/Services/CommandBar/CommandBarUnits.swift
        Sources/Nex/Services/CommandBar/CommandBarCurrency.swift
        Sources/Nex/Services/CommandBar/CommandBarEmoji.swift
        Sources/Nex/Services/CommandBar/CommandBarLinks.swift
        Sources/Nex/Services/CommandBar/CommandBarDates.swift
        Sources/Nex/Services/WorldClock/WorldClockSupport.swift
        Sources/Nex/Services/SelectionBar/SelectionBarSupport.swift
        Sources/Nex/Services/LinkRouter/LinkRouterSupport.swift
        Sources/Nex/Services/Downloader/VideoDownloadSupport.swift
        Sources/Nex/Services/KeyClick/KeyClickSupport.swift
        Sources/Nex/Services/WindowLayout/WindowSwipeSupport.swift
        Sources/Nex/Services/CommandBar/CommandBarRowShortcuts.swift
        Sources/Nex/Services/CommandBar/CommandBarSystemSettingsSupport.swift
        Sources/Nex/Services/CommandBar/CommandBarFileSearchSupport.swift
        Sources/Nex/Services/CommandBar/CommandBarQueryMemory.swift
        Sources/Nex/Services/SpotlightNamesSupport.swift
        Sources/Nex/Services/QuickTools/MicMuteSupport.swift
        Sources/Nex/Services/QuickTools/QuickTogglesSupport.swift
        Sources/Nex/Services/QuickTools/ScreenshotCapturePolicy.swift
        Sources/Nex/Services/QuickTools/ScreenshotSupport.swift
        Sources/Nex/Services/QuickTools/RecentCaptureStore.swift
        Sources/Nex/Services/QuickTools/ScreenshotSharingSupport.swift
        Sources/Nex/Services/QuickTools/WindowActivationPolicy.swift
        Sources/Nex/Services/KeyboardDebounce/KeyboardDebounceSupport.swift
        Sources/Nex/Services/SuperKey/SuperKeySupport.swift
        Sources/Nex/Services/KeyRemap/KeyRemapSupport.swift
        Sources/Nex/Services/KeyRemap/KeyRemapLayout.swift
        Sources/Nex/Services/KeyRemap/KeyActionSupport.swift
        Sources/Nex/Services/KeyRemap/KeydExport.swift
        Sources/Nex/Core/KeyRemapStrings.swift
        Sources/Nex/Core/KeyActionStrings.swift
        Sources/Nex/Core/BrandIconStrings.swift
        Sources/Nex/Core/PasswordsStrings.swift
        Sources/Nex/Services/Passwords/PasswordsSupport.swift
        Sources/Nex/Services/Passwords/PasswordsCrypto.swift
        Sources/Nex/Services/Passwords/PasswordsModels.swift
        Sources/Nex/Services/Passwords/PasswordsClient.swift
        Tests/PasswordsTests.swift
        Sources/Nex/Services/SuperKey/SuperKeyMappingGuard.swift
        Sources/Nex/Core/SuperKeyStrings.swift
        Sources/Nex/Services/SessionActivity.swift
        Sources/Nex/Services/SessionActivitySupport.swift
        Sources/Nex/Services/ScrollWheelSupport.swift
        Sources/Nex/Services/SmoothScrollSupport.swift
        Sources/Nex/Services/MouseAcceleration/MouseAccelerationSupport.swift
        Sources/Nex/Services/FocusFollowsMouse/FocusFollowsMouseSupport.swift
        Sources/Nex/Services/Switcher/SwitcherModels.swift
        Sources/Nex/Services/Switcher/SwitcherSupport.swift
        Sources/Nex/Services/Switcher/SpaceHopSupport.swift
        Sources/Nex/Services/Switcher/WindowUseOrder.swift
        Sources/Nex/Services/Switcher/QuickSwitchSupport.swift
        Sources/Nex/Services/Notch/NotchSupport.swift
        Sources/Nex/Services/Notch/NotchGlanceSupport.swift
        Sources/Nex/Services/KeySounds/KeySoundPacks.swift
        Sources/Nex/Services/BatteryCare/BatteryCareSupport.swift
        Sources/Nex/Services/Metrics/MetricFormat.swift
        Sources/Nex/Services/Metrics/VMStatisticsDecoder.swift
        Sources/Nex/Services/KeepAwakeAutomationSupport.swift
        Sources/Nex/Services/SudoersSupport.swift
        Sources/Nex/Services/Metrics/BatteryTimeSupport.swift
        Sources/Nex/Services/BoundedProcessRunner.swift
        Sources/Nex/Services/DetachedProcess.swift
        Sources/Nex/Services/ShellSupport.swift
        Sources/Nex/Services/Metrics/NetworkProcessSupport.swift
        Sources/Nex/Services/Metrics/NetworkSampler.swift
        Sources/Nex/Services/Metrics/SpeedTest.swift
        Sources/Nex/Services/Metrics/PeripheralBatterySupport.swift
        Sources/Nex/Services/Metrics/DiskSupport.swift
        Sources/Nex/Services/Metrics/MonitorSamplingPolicy.swift
        Sources/Nex/Services/Metrics/MaxCapacityProbe.swift
        Sources/Nex/Services/Metrics/TemperatureSensorSelector.swift
        Sources/Nex/Services/Metrics/SustainedAlertGate.swift
        Sources/Nex/Services/WindowLayout/WindowLayoutSupport.swift
        Sources/Nex/Services/WindowLayout/WindowGestureSupport.swift
        Sources/Nex/Core/WindowDirectionalStrings.swift
        Sources/Nex/Services/CleaningMode/CleaningUnlockCounter.swift
        Sources/Nex/Services/Display/ExtraBrightnessSupport.swift
        Sources/Nex/Services/Display/BrightnessSupport.swift
        Sources/Nex/Services/Cleaner/CleanerSupport.swift
        Sources/Nex/Services/Cleaner/CleanerPolicy.swift
        Sources/Nex/Services/Cleaner/CleanerSchedule.swift
        Sources/Nex/Services/Uninstall/UninstallerSupport.swift
        Sources/Nex/Services/ManagedDownloads/WhatsAppDownloadSupport.swift
        Sources/Nex/Services/ClaudeUsage/ClaudeUsageModels.swift
        Sources/Nex/Services/ClaudeUsage/ClaudeUsageClient.swift
        Sources/Nex/Services/ClaudeUsage/ClaudeLocalUsage.swift
        Sources/Nex/Services/Nexfold/NexfoldFoldGeometry.swift
        Sources/Nex/Services/Nexfold/NexfoldHomography.swift
        Sources/Nex/Services/Nexfold/NexfoldDampedSpring.swift
        Sources/Nex/Services/Nexfold/NexfoldFoldCurve.swift
        Sources/Nex/Services/Nexfold/NexfoldHingeAngleTracker.swift
        Sources/Nex/Services/Nexfold/NexfoldFoldDecider.swift
        Sources/Nex/Services/Nexfold/NexfoldSimulatedFoldSweep.swift
        Sources/Nex/Services/Nexfold/NexfoldFoldAppearance.swift
        Sources/Nex/Services/Display/DisplayModesSupport.swift
        Sources/Nex/Services/Display/DisplayAdjustmentsSupport.swift
        Sources/Nex/Services/Display/DisplayArrangementSupport.swift
        Sources/Nex/Services/Cleaner/StorageToolsSupport.swift
        Sources/Nex/Core/StorageToolsStrings.swift
        Tests/MetricsTests.swift
        Tests/RecentCaptureStoreTests.swift
        Tests/RecorderPresetImageStoreTests.swift
        Tests/SpeedTestTests.swift
        Tests/ClaudeUsageTests.swift
        Tests/DisplayModesTests.swift
        Tests/DisplayAdjustmentsTests.swift
        Tests/KeySoundTests.swift
        Tests/WindowLayoutCustomTests.swift
        Tests/NotchGlanceTests.swift
    )
    TEST_OBJECT_DIR="build/objects/tests"
    (( CLEAN )) && rm -rf "$TEST_OBJECT_DIR"
    mkdir -p "$TEST_OBJECT_DIR"
    write_swift_output_file_map "$TEST_OBJECT_DIR/output-file-map.json" "$TEST_OBJECT_DIR" "${TEST_SOURCES[@]}"
    swiftc -Onone -incremental -j "$(sysctl -n hw.logicalcpu)" \
        -output-file-map "$TEST_OBJECT_DIR/output-file-map.json" \
        -target "$TARGET" -sdk "$SDK" "${SDK_COMPAT_FLAGS[@]}" \
        "${VM_STATISTICS_COMPAT_FLAGS[@]}" \
        "${TEST_SOURCES[@]}" \
        -o build/metrics-tests
    # `set -e` would end the script on a failing run before the sweep below.
    test_status=0
    ./build/metrics-tests || test_status=$?
    ./build/metrics-tests --render-guard-selftest --snapshot || test_status=1
    ./build/metrics-tests --render-guard-selftest --pet-bench || test_status=1
    # The two side suites run only when what they test changed since they
    # last passed: the preference sweep lives in this script, the wallpaper
    # engine in its own folder. --clean runs them regardless.
    suite_fingerprint() { { for item in "$@"; do find "$item" -type f -not -name '.DS_Store' -not -path '*/.build/*' -print0; done | sort -z | xargs -0 shasum; } | shasum | cut -d' ' -f1; }
    cleanup_hash="$(suite_fingerprint build.sh Tests/PreferenceCleanupTests.sh)"
    if (( CLEAN )) || [[ "$(cat build/cleanup-tests.hash 2>/dev/null)" != "$cleanup_hash" ]]; then
        ./Tests/PreferenceCleanupTests.sh && echo "$cleanup_hash" > build/cleanup-tests.hash || test_status=1
    else
        echo "PREFERENCE CLEANUP TESTS unchanged, skipped"
    fi
    # The wallpaper engine keeps the swift-testing suite it arrived with; the
    # harness above cannot run `#expect`, so it runs as its own package.
    engine_hash="$(suite_fingerprint Sources/Nex/Services/Nexwall/Core Tests/NexwallCore)"
    if (( CLEAN )) || [[ "$(cat build/engine-tests.hash 2>/dev/null)" != "$engine_hash" ]]; then
        echo "▸ Wallpaper engine tests…"
        # A stalled video encode must fail the run in minutes, not hold a CI
        # runner for hours: a watchdog ends the test process after ten.
        engine_log="$(mktemp)"
        swift test --package-path Tests/NexwallCore > "$engine_log" 2>&1 &
        engine_pid=$!
        ( sleep 600; pkill -f "NexwallCorePackageTests|swiftpm-testing-helper" || true; kill $engine_pid || true ) 2>/dev/null &
        engine_watchdog=$!
        wait $engine_pid || true
        kill $engine_watchdog 2>/dev/null || true
        tail -1 "$engine_log" >&2
        if grep -q "Test run with .* passed" "$engine_log"; then
            echo "$engine_hash" > build/engine-tests.hash
        else
            tail -40 "$engine_log" >&2
            test_status=1
        fi
        rm -f "$engine_log"
    else
        echo "▸ Wallpaper engine unchanged, its tests skipped"
    fi
    discard_test_preferences || test_status=1
    exit $test_status
fi

echo "▸ Compiling ($BUILD_CONFIGURATION) against $(basename "$SDK")…"
APP_SOURCES=(Sources/Nex/**/*.swift)
if (( DEV )); then
    APP_OBJECT_DIR="build/objects/$EXECUTABLE"
    mkdir -p build "$APP_OBJECT_DIR"
    APP_OUTPUT_FILE_MAP="$APP_OBJECT_DIR/output-file-map.json"
    write_swift_output_file_map "$APP_OUTPUT_FILE_MAP" "$APP_OBJECT_DIR" "${APP_SOURCES[@]}"
    swiftc "${APP_OPTIMIZATION_FLAGS[@]}" -incremental -j "$(sysctl -n hw.logicalcpu)" \
        -output-file-map "$APP_OUTPUT_FILE_MAP" \
        -target "$TARGET" -sdk "$SDK" "${SDK_COMPAT_FLAGS[@]}" "${VM_STATISTICS_COMPAT_FLAGS[@]}" "${HID_EVENT_SYSTEM_FLAGS[@]}" \
        "${BUILD_VARIANT_FLAGS[@]}" \
        "${APP_SOURCES[@]}" -o "build/$EXECUTABLE"
else
    # A shipping (universal) or --clean build starts from nothing; an ordinary
    # install builds on the last one and recompiles only what changed, which is
    # what turns a ten-minute install into one.
    (( UNIVERSAL || CLEAN )) && rm -rf build.noindex && mkdir -p build.noindex
    mkdir -p build
    # The const-values side output feeds appintentsmetadataprocessor below.
    # Without Metadata.appintents in the bundle, Shortcuts, Spotlight and Siri
    # never see Nex's App Intents.
    print -r -- '["AppIntent","EntityQuery","AppEntity","TransientEntity","AppEnum","AppShortcutProviding","AppShortcutsProvider","AnyResolverProviding","AppIntentsPackage","DynamicOptionsProvider","_IntentValueRepresentable","_AssistantIntentsProvider","_GenerativeFunctionExtractable","IntentValueQuery","Resolver","ControlConfigurationIntent"]' \
        > build/const-protocols.json
    INTENTS_OBJECT_DIR="$PWD/build/objects/$EXECUTABLE"
    mkdir -p "$INTENTS_OBJECT_DIR"
    write_swift_const_values_map "$INTENTS_OBJECT_DIR/output-file-map.json" "$INTENTS_OBJECT_DIR" "${APP_SOURCES[@]}"
    swiftc "${APP_OPTIMIZATION_FLAGS[@]}" -incremental -j "$(sysctl -n hw.logicalcpu)" \
        -output-file-map "$INTENTS_OBJECT_DIR/output-file-map.json" -target "$TARGET" -sdk "$SDK" \
        "${SDK_COMPAT_FLAGS[@]}" "${VM_STATISTICS_COMPAT_FLAGS[@]}" "${HID_EVENT_SYSTEM_FLAGS[@]}" "${BUILD_VARIANT_FLAGS[@]}" \
        -Xfrontend -const-gather-protocols-file -Xfrontend "$PWD/build/const-protocols.json" \
        -emit-const-values \
        "${APP_SOURCES[@]}" -o "build/$EXECUTABLE"

    echo "▸ Extracting App Intents metadata…"
    INTENTS_PROCESSOR="$(xcrun --find appintentsmetadataprocessor 2>/dev/null || true)"
    if [[ -n "$INTENTS_PROCESSOR" ]]; then
        print -rl -- "${APP_SOURCES[@]/#/$PWD/}" > build/intents-sources.txt
        for source in "${APP_SOURCES[@]}"; do
            artifact="${source//\//__}"
            print -r -- "$INTENTS_OBJECT_DIR/${artifact%.swift}.swiftconstvalues"
        done > build/intents-consts.txt
        if "$INTENTS_PROCESSOR" --output "$PWD/build/appintents" \
            --toolchain-dir "$(dirname "$(dirname "$(dirname "$INTENTS_PROCESSOR")")")" \
            --module-name "$EXECUTABLE" --sdk-root "$SDK" \
            --xcode-version "$(xcodebuild -version 2>/dev/null | awk '/Build version/{print $3}')" \
            --platform-family macOS --deployment-target 14.0 --target-triple "$TARGET" \
            --source-file-list "$PWD/build/intents-sources.txt" \
            --swift-const-vals-list "$PWD/build/intents-consts.txt" >/dev/null 2>&1; then
            echo "✓ App Intents metadata"
        else
            rm -rf build/appintents
            echo "  App Intents metadata skipped: processor failed"
        fi
    else
        echo "  App Intents metadata skipped: appintentsmetadataprocessor not found (needs Xcode)"
    fi

    if (( UNIVERSAL )); then
        echo "▸ Compiling Intel slice (x86_64)…"
        swiftc "${APP_OPTIMIZATION_FLAGS[@]}" -num-threads "$(sysctl -n hw.logicalcpu)" \
            -target "x86_64-apple-macosx14.0" -sdk "$SDK" \
            "${SDK_COMPAT_FLAGS[@]}" "${VM_STATISTICS_COMPAT_FLAGS[@]}" "${HID_EVENT_SYSTEM_FLAGS[@]}" "${BUILD_VARIANT_FLAGS[@]}" \
            "${APP_SOURCES[@]}" -o "build/$EXECUTABLE-x86_64"
        lipo -create "build/$EXECUTABLE" "build/$EXECUTABLE-x86_64" -output "build/$EXECUTABLE-universal"
        mv "build/$EXECUTABLE-universal" "build/$EXECUTABLE"
    fi
fi

# The small helpers change rarely: each is rebuilt only when its sources, the
# SDK or the build kind changed since the last build that made it.
FRESH_HASH=""
fresh() {
    local output="$1" key="$2"
    shift 2
    FRESH_HASH="$( { shasum "$@"; print -r -- "$TARGET $UNIVERSAL $DEV $SDK $APP_BUNDLE_ID"; } | shasum | cut -d' ' -f1)"
    [[ -e "$output" && "$(cat "build/$key.hash" 2>/dev/null)" == "$FRESH_HASH" ]]
}

FAN_HELPER_SOURCES=(
    Sources/Nex/Services/FanControl/FanControlSupport.swift
    Sources/Nex/Services/FanControl/FanControlXPC.swift
    Sources/Nex/Services/SystemMonitor/SMCClient.swift
    Sources/Nex/Services/Metrics/TemperatureSensorSelector.swift
    Sources/Nex/Services/FanControl/FanControlHardware.swift
    Sources/FanControlHelper/main.swift
)
if fresh "build/$FAN_HELPER_ID" fan-helper "${FAN_HELPER_SOURCES[@]}"; then
    echo "▸ Fan helper unchanged, reusing it"
else
echo "▸ Compiling protected fan helper…"
swiftc -O -target "$TARGET" -sdk "$SDK" "${SDK_COMPAT_FLAGS[@]}" "${BUILD_VARIANT_FLAGS[@]}" \
    "${FAN_HELPER_SOURCES[@]}" \
    -o "build/$FAN_HELPER_ID"
"build/$FAN_HELPER_ID" --selftest
if (( UNIVERSAL )); then
    swiftc -O -target "x86_64-apple-macosx14.0" -sdk "$SDK" "${SDK_COMPAT_FLAGS[@]}" "${BUILD_VARIANT_FLAGS[@]}" \
        Sources/Nex/Services/FanControl/FanControlSupport.swift \
        Sources/Nex/Services/FanControl/FanControlXPC.swift \
        Sources/Nex/Services/SystemMonitor/SMCClient.swift \
        Sources/Nex/Services/Metrics/TemperatureSensorSelector.swift \
        Sources/Nex/Services/FanControl/FanControlHardware.swift \
        Sources/FanControlHelper/main.swift \
        -o "build/$FAN_HELPER_ID-x86_64"
    lipo -create "build/$FAN_HELPER_ID" "build/$FAN_HELPER_ID-x86_64" -output "build/$FAN_HELPER_ID.universal"
    mv "build/$FAN_HELPER_ID.universal" "build/$FAN_HELPER_ID"
fi
echo "$FRESH_HASH" > build/fan-helper.hash
fi

BATTERY_TOOL_SOURCES=(
    Sources/Nex/Services/FanControl/FanControlSupport.swift
    Sources/Nex/Services/Metrics/TemperatureSensorSelector.swift
    Sources/Nex/Services/SystemMonitor/SMCClient.swift
    Sources/BatteryTool/main.swift
)
if fresh "build/$BATTERY_TOOL" battery-tool "${BATTERY_TOOL_SOURCES[@]}"; then
    echo "▸ Battery tool unchanged, reusing it"
else
echo "▸ Compiling battery tool…"
swiftc -O -target "$TARGET" -sdk "$SDK" "${SDK_COMPAT_FLAGS[@]}" \
    "${BATTERY_TOOL_SOURCES[@]}" \
    -o "build/$BATTERY_TOOL"
if (( UNIVERSAL )); then
    swiftc -O -target "x86_64-apple-macosx14.0" -sdk "$SDK" "${SDK_COMPAT_FLAGS[@]}" \
        Sources/Nex/Services/FanControl/FanControlSupport.swift \
        Sources/Nex/Services/Metrics/TemperatureSensorSelector.swift \
        Sources/Nex/Services/SystemMonitor/SMCClient.swift \
        Sources/BatteryTool/main.swift \
        -o "build/$BATTERY_TOOL-x86_64"
    lipo -create "build/$BATTERY_TOOL" "build/$BATTERY_TOOL-x86_64" -output "build/$BATTERY_TOOL.universal"
    mv "build/$BATTERY_TOOL.universal" "build/$BATTERY_TOOL"
fi
echo "$FRESH_HASH" > build/battery-tool.hash
fi

if fresh "build/$NOW_PLAYING_ADAPTER" now-playing Sources/NowPlayingAdapter/NowPlayingAdapter.swift; then
    echo "▸ Now Playing adapter unchanged, reusing it"
else
echo "▸ Compiling Now Playing adapter…"
swiftc -O -target "$TARGET" -sdk "$SDK" "${SDK_COMPAT_FLAGS[@]}" -emit-library \
    -module-name NexNowPlaying \
    Sources/NowPlayingAdapter/NowPlayingAdapter.swift \
    -o "build/$NOW_PLAYING_ADAPTER"
if (( UNIVERSAL )); then
    swiftc -O -target "x86_64-apple-macosx14.0" -sdk "$SDK" "${SDK_COMPAT_FLAGS[@]}" -emit-library \
        -module-name NexNowPlaying \
        Sources/NowPlayingAdapter/NowPlayingAdapter.swift \
        -o "build/$NOW_PLAYING_ADAPTER-x86_64"
    lipo -create "build/$NOW_PLAYING_ADAPTER" "build/$NOW_PLAYING_ADAPTER-x86_64" -output "build/$NOW_PLAYING_ADAPTER.universal"
    mv "build/$NOW_PLAYING_ADAPTER.universal" "build/$NOW_PLAYING_ADAPTER"
fi
echo "$FRESH_HASH" > build/now-playing.hash
fi

# Nexpad (Sources/Nexpad) is built here and bundled as
# a helper app that Nex launches. It needs full Xcode; with Command Line
# Tools alone the app builds without a grid and the Nexpad button says so.
# ENABLE_PREVIEWS=YES makes its script phase skip the SwiftUpdater helper: a
# copy that lives inside Nex must not update itself out from under Nex.
NEXPAD_APP=""
NEXPAD_ARCH_FLAGS=()
(( UNIVERSAL )) && NEXPAD_ARCH_FLAGS=(ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO)
if [[ -f Sources/Nexpad/Nexpad.xcodeproj/project.pbxproj ]] \
    && xcodebuild -version >/dev/null 2>&1; then
    # Rebuilt only when its sources changed: the fingerprint covers every
    # file under Sources/Nexpad and the architecture choice.
    NEXPAD_PRODUCT="build/nexpad/Build/Products/Release/Nexpad.app"
    NEXPAD_HASH="$( { find Sources/Nexpad -type f -not -name '.DS_Store' -print0 | sort -z | xargs -0 shasum; echo "$UNIVERSAL"; } | shasum | cut -d' ' -f1)"
    if [[ -d "$NEXPAD_PRODUCT" && "$(cat build/nexpad.hash 2>/dev/null)" == "$NEXPAD_HASH" ]]; then
        echo "▸ Nexpad unchanged, reusing the last build"
        NEXPAD_APP="$NEXPAD_PRODUCT"
    else
    echo "▸ Building Nexpad…"
    if xcodebuild -project Sources/Nexpad/Nexpad.xcodeproj -scheme Nexpad \
        -configuration Release -derivedDataPath build/nexpad \
        CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO \
        ENABLE_PREVIEWS=YES "${NEXPAD_ARCH_FLAGS[@]}" -quiet build >/dev/null 2>&1; then
        NEXPAD_APP="build/nexpad/Build/Products/Release/Nexpad.app"
        echo "$NEXPAD_HASH" > build/nexpad.hash
    else
        echo "  Nexpad skipped: Sources/Nexpad did not build (see build/nexpad)"
    fi
    fi
else
    echo "  Nexpad skipped: full Xcode is needed to build Sources/Nexpad"
fi

# The icon only changes with its script or the brand art; the interpreter
# start alone costs seconds, so an unchanged icon is reused.
ICON_HASH="$( { shasum Tools/MakeIcon.swift; find Resources/Brand -type f -print0 | sort -z | xargs -0 shasum; } | shasum | cut -d' ' -f1)"
if [[ -f build/AppIcon.icns && -f build/MenuBarIcon.png && "$(cat build/icon.hash 2>/dev/null)" == "$ICON_HASH" ]]; then
    echo "▸ App icon unchanged, reusing it"
else
    echo "▸ Generating app icon…"
    swift Tools/MakeIcon.swift build/AppIcon.iconset && echo "$ICON_HASH" > build/icon.hash
fi
xattr -c -r build/AppIcon.iconset build/AppIcon.icns build/AppIcon-Light.icns build/AppIcon-Mono.icns build/AppIcon-Tinted.icns build/MenuBarIcon.png build/MenuBarIcon@2x.png build/BrandMark.png 2>/dev/null || true
ACTOOL_BIN="$(xcrun --find actool 2>/dev/null || true)"
ICON_TMP="$(mktemp -d)"
ADAPTIVE_SKIP=""
if [[ -z "$ACTOOL_BIN" ]]; then
    ADAPTIVE_SKIP="actool not found (adaptive icons need Xcode 26+)"
elif fresh build/Assets.car icon-catalog Resources/Brand/AppIcon.icon/**/*(.); then
    echo "▸ Adaptive icon catalog unchanged, reusing it"
else
    echo "▸ Compiling adaptive icon catalog…"
    # actool crashes on File Provider-synced paths, so compile a local copy.
    ditto "Resources/Brand/AppIcon.icon" "$ICON_TMP/AppIcon.icon"
    # Xcode 27 beta actool requires the --compile target directory to already exist.
    mkdir -p "$ICON_TMP/catalog"
    if "$ACTOOL_BIN" "$ICON_TMP/AppIcon.icon" \
            --compile "$ICON_TMP/catalog" \
            --app-icon AppIcon \
            --platform macosx \
            --target-device mac \
            --minimum-deployment-target 14.0 \
            --enable-on-demand-resources NO \
            --output-partial-info-plist "$ICON_TMP/partial-info.plist" \
            >"$ICON_TMP/actool.log" 2>&1 && [[ -s "$ICON_TMP/catalog/Assets.car" ]]; then
        mv "$ICON_TMP/catalog/Assets.car" build/Assets.car
        echo "$FRESH_HASH" > build/icon-catalog.hash
    else
        ADAPTIVE_SKIP="actool could not compile the catalog"
    fi
fi
if [[ -n "$ADAPTIVE_SKIP" ]]; then
    cp "$ICON_TMP/actool.log" build/actool-failure.log 2>/dev/null || true
    echo "  adaptive icon skipped: $ADAPTIVE_SKIP (Dock falls back to AppIcon.icns)"
fi
# --- widgets: WidgetKit extension + Control Center control (skipped without Xcode/WidgetKit)
WIDGETS_APPEX=""
if [[ -x Tools/build-widgets.sh ]]; then
    if fresh build/widgets/NexWidgets.appex widgets Sources/Widgets/*.swift Tools/build-widgets.sh \
        Tools/widgets.entitlements; then
        echo "▸ Widgets unchanged, reusing them"
        WIDGETS_APPEX="build/widgets/NexWidgets.appex"
    else
        WIDGETS_APPEX="$(NEX_BUNDLE_ID="$APP_BUNDLE_ID" Tools/build-widgets.sh build/widgets | tail -1)" || WIDGETS_APPEX=""
        [[ "$WIDGETS_APPEX" == *.appex && -d "$WIDGETS_APPEX" ]] && echo "$FRESH_HASH" > build/widgets.hash || WIDGETS_APPEX=""
    fi
fi
echo "▸ Assembling and signing bundle…"
STAGE_TMP="$(mktemp -d)"
STAGE="$STAGE_TMP/$APP_NAME.app"
mkdir -p "$STAGE/Contents/MacOS" "$STAGE/Contents/Resources" \
    "$STAGE/Contents/Library/LaunchDaemons" "$STAGE/Contents/Library/LaunchServices"
cp "build/$EXECUTABLE" "$STAGE/Contents/MacOS/$EXECUTABLE"
cp "build/$FAN_HELPER_ID" "$STAGE/Contents/Library/LaunchServices/$FAN_HELPER_ID"
mkdir -p "$STAGE/Contents/Frameworks"
cp "build/$NOW_PLAYING_ADAPTER" "$STAGE/Contents/Frameworks/$NOW_PLAYING_ADAPTER"
cp "build/$BATTERY_TOOL" "$STAGE/Contents/Frameworks/$BATTERY_TOOL"
cp Resources/now-playing.pl "$STAGE/Contents/Resources/now-playing.pl"
cp Resources/com.nex.app.fan-control.plist \
    "$STAGE/Contents/Library/LaunchDaemons/$FAN_HELPER_ID.plist"
cp Resources/Info.plist "$STAGE/Contents/Info.plist"
# A fork points updates, issues and links at itself: NEX_REPOSITORY_URL=https://github.com/you/your-fork
if [[ -n "${NEX_REPOSITORY_URL:-}" ]]; then
    /usr/libexec/PlistBuddy -c "Set :NexRepositoryURL $NEX_REPOSITORY_URL" "$STAGE/Contents/Info.plist" 2>/dev/null \
        || /usr/libexec/PlistBuddy -c "Add :NexRepositoryURL string $NEX_REPOSITORY_URL" "$STAGE/Contents/Info.plist"
fi
if [[ -n "$NEXPAD_APP" ]]; then
    NEXPAD_STAGE="$STAGE/Contents/Helpers/Nexpad.app"
    mkdir -p "$STAGE/Contents/Helpers"
    ditto --noextattr --noqtn "$NEXPAD_APP" "$NEXPAD_STAGE"
    # Its own name and id inside our bundle, so its settings stay its own.
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $APP_BUNDLE_ID.nexpad" "$NEXPAD_STAGE/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleName Nexpad" "$NEXPAD_STAGE/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName Nexpad" "$NEXPAD_STAGE/Contents/Info.plist" 2>/dev/null \
        || /usr/libexec/PlistBuddy -c "Add :CFBundleDisplayName string Nexpad" "$NEXPAD_STAGE/Contents/Info.plist"
fi
if [[ -n "$WIDGETS_APPEX" ]]; then
    mkdir -p "$STAGE/Contents/PlugIns"
    ditto --noextattr --noqtn "$WIDGETS_APPEX" "$STAGE/Contents/PlugIns/NexWidgets.appex"
fi
cp CHANGELOG.md "$STAGE/Contents/Resources/CHANGELOG.md"
[[ -d build/appintents/Metadata.appintents ]] \
    && ditto build/appintents/Metadata.appintents "$STAGE/Contents/Resources/Metadata.appintents"
for lproj in Resources/*.lproj(N); do
    cp -R "$lproj" "$STAGE/Contents/Resources/"
done
if (( DEV )); then
    # A distinct identity so the Developer build installs and runs next to the
    # official app, with its own permissions, preferences and login item.
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.nex.app.dev" "$STAGE/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleName Nex (Developer)" "$STAGE/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName Nex (Developer)" "$STAGE/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleExecutable $EXECUTABLE" "$STAGE/Contents/Info.plist"
    FAN_PLIST="$STAGE/Contents/Library/LaunchDaemons/$FAN_HELPER_ID.plist"
    /usr/libexec/PlistBuddy -c "Set :Label $FAN_HELPER_ID" "$FAN_PLIST"
    /usr/libexec/PlistBuddy -c "Set :BundleProgram Contents/Library/LaunchServices/$FAN_HELPER_ID" "$FAN_PLIST"
    /usr/libexec/PlistBuddy -c "Delete :MachServices:com.nex.app.fan-control" "$FAN_PLIST"
    /usr/libexec/PlistBuddy -c "Add :MachServices:$FAN_HELPER_ID bool true" "$FAN_PLIST"
    # Stamp the source commit + build time so the running dev app shows (in About)
    # exactly which code it was compiled from. Lets you verify it matches HEAD before
    # testing, instead of unknowingly running a stale build. Dev-only; never shipped.
    SHA="$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
    [[ -n "$(git status --porcelain 2>/dev/null)" ]] && SHA="$SHA-dirty"
    /usr/libexec/PlistBuddy -c "Add :NexBuildCommit string '$SHA · $(date '+%Y-%m-%d %H:%M')'" "$STAGE/Contents/Info.plist"
    echo "  stamped dev build: $SHA"
fi
FAN_HELPER_VERSION="$(
    export LC_ALL=C
    /usr/bin/shasum -a 256 \
        "$STAGE/Contents/Library/LaunchServices/$FAN_HELPER_ID" \
        "$STAGE/Contents/Library/LaunchDaemons/$FAN_HELPER_ID.plist" \
        | /usr/bin/awk '{print $1}' | /usr/bin/shasum -a 256 \
        | /usr/bin/awk '{print $1}'
)"
/usr/libexec/PlistBuddy -c "Add :NexFanControlHelperVersion string '$FAN_HELPER_VERSION'" \
    "$STAGE/Contents/Info.plist"
printf 'APPL????' > "$STAGE/Contents/PkgInfo"
cp build/AppIcon.icns "$STAGE/Contents/Resources/AppIcon.icns"
for variant in Light Mono Tinted; do
    cp "build/AppIcon-$variant.icns" "$STAGE/Contents/Resources/AppIcon-$variant.icns"
done
cp build/MenuBarIcon.png build/MenuBarIcon@2x.png build/BrandMark.png "$STAGE/Contents/Resources/"
if [[ -f build/Assets.car ]]; then
    cp build/Assets.car "$STAGE/Contents/Resources/Assets.car"
fi
if [[ -d Resources/Gifs ]]; then
    mkdir -p "$STAGE/Contents/Resources/Gifs"
    cp Resources/Gifs/*.gif "$STAGE/Contents/Resources/Gifs/"
fi
if [[ -d Resources/Images ]]; then
    mkdir -p "$STAGE/Contents/Resources/Images"
    cp Resources/Images/* "$STAGE/Contents/Resources/Images/"
fi
# Recorded switch sounds, one folder per switch, with their licence.
if [[ -d Resources/KeySounds ]]; then
    ditto --noextattr --noqtn Resources/KeySounds "$STAGE/Contents/Resources/KeySounds"
fi
xattr -c -r "$STAGE" 2>/dev/null || true

# Signing, in order of preference:
#   1. Developer ID Application — the real, Apple-issued identity used for
#      notarized releases. Signed with the hardened runtime (required for
#      notarization), the app's entitlements and a secure timestamp. Gives a
#      stable, team-based designated requirement, so permissions persist across
#      updates AND Gatekeeper shows no "unverified developer" warning.
#   2. "Nex Signing" — the legacy stable self-signed identity, kept
#      as a fallback so contributors without a Developer ID still get a constant
#      designated requirement across their local builds.
#   3. Ad-hoc — fresh clone with no identity at all.
DEVID="$(developer_id_identity)"
codesign_app() {
    local target="$1"
    if [[ -n "$DEVID" ]]; then
        codesign_with_timestamp_retry --force --strip-disallowed-xattrs --options runtime --timestamp \
            --entitlements "$ENTITLEMENTS" --sign "$DEVID" "$target"
    elif legacy_identity_installed; then
        codesign --force --strip-disallowed-xattrs --sign "$LEGACY_IDENTITY" "$target"
    else
        codesign --force --strip-disallowed-xattrs --sign - "$target"
    fi
}

# The nested app is signed deep with the same identity, before the bundle
# around it; hardened runtime on it would need its own entitlements review.
codesign_nexpad() {
    local target="$1"
    if [[ -n "$DEVID" ]]; then
        codesign_with_timestamp_retry --force --deep --strip-disallowed-xattrs --timestamp \
            --sign "$DEVID" "$target"
    elif legacy_identity_installed; then
        codesign --force --deep --strip-disallowed-xattrs --sign "$LEGACY_IDENTITY" "$target"
    else
        codesign --force --deep --strip-disallowed-xattrs --sign - "$target"
    fi
}

codesign_fan_helper() {
    local target="$1"
    if [[ -n "$DEVID" ]]; then
        codesign_with_timestamp_retry --force --strip-disallowed-xattrs --options runtime --timestamp \
            --identifier "$FAN_HELPER_ID" --sign "$DEVID" "$target"
    elif legacy_identity_installed; then
        codesign --force --strip-disallowed-xattrs --identifier "$FAN_HELPER_ID" \
            --sign "$LEGACY_IDENTITY" "$target"
    else
        codesign --force --strip-disallowed-xattrs --identifier "$FAN_HELPER_ID" --sign - "$target"
    fi
}

codesign_battery_tool() {
    local target="$1"
    if [[ -n "$DEVID" ]]; then
        codesign_with_timestamp_retry --force --strip-disallowed-xattrs --options runtime --timestamp \
            --identifier "$BATTERY_TOOL_ID" --sign "$DEVID" "$target"
    elif legacy_identity_installed; then
        codesign --force --strip-disallowed-xattrs --identifier "$BATTERY_TOOL_ID" \
            --sign "$LEGACY_IDENTITY" "$target"
    else
        codesign --force --strip-disallowed-xattrs --identifier "$BATTERY_TOOL_ID" --sign - "$target"
    fi
}

codesign_now_playing_adapter() {
    local target="$1"
    if [[ -n "$DEVID" ]]; then
        codesign_with_timestamp_retry --force --strip-disallowed-xattrs --options runtime --timestamp \
            --identifier "$NOW_PLAYING_ADAPTER_ID" --sign "$DEVID" "$target"
    elif legacy_identity_installed; then
        codesign --force --strip-disallowed-xattrs --identifier "$NOW_PLAYING_ADAPTER_ID" \
            --sign "$LEGACY_IDENTITY" "$target"
    else
        codesign --force --strip-disallowed-xattrs --identifier "$NOW_PLAYING_ADAPTER_ID" --sign - "$target"
    fi
}

# widgets: the sandboxed appex needs its own entitlements, signed before the app.
codesign_widgets() {
    local appex="$1/Contents/PlugIns/NexWidgets.appex"
    [[ -d "$appex" ]] || return 0
    local id="${DEVID:--}"
    [[ -z "$DEVID" ]] && legacy_identity_installed && id="$LEGACY_IDENTITY"
    local opts=(); [[ -n "$DEVID" ]] && opts=(--options runtime --timestamp)
    codesign --force --strip-disallowed-xattrs "${opts[@]}" --entitlements Tools/widgets.entitlements --sign "$id" "$appex"
}

sign_bundle() {
    local bundle="$1"
    local executable="$bundle/Contents/MacOS/$EXECUTABLE"
    local helper="$bundle/Contents/Library/LaunchServices/$FAN_HELPER_ID"
    local adapter="$bundle/Contents/Frameworks/$NOW_PLAYING_ADAPTER"
    local battery="$bundle/Contents/Frameworks/$BATTERY_TOOL"
    local nexpad="$bundle/Contents/Helpers/Nexpad.app"

    if [[ -n "$DEVID" ]]; then
        echo "  signing with Developer ID (hardened runtime): $DEVID"
    elif legacy_identity_installed; then
        echo "  signing with legacy self-signed identity: $LEGACY_IDENTITY"
    else
        echo "  signing ad-hoc (no identity installed — run Tools/setup-signing.sh)"
    fi
    [[ -d "$nexpad" ]] && codesign_nexpad "$nexpad"
    [[ -f "$helper" ]] && codesign_fan_helper "$helper"
    [[ -f "$adapter" ]] && codesign_now_playing_adapter "$adapter"
    [[ -f "$battery" ]] && codesign_battery_tool "$battery"
    codesign_widgets "$bundle"
    codesign_app "$bundle"

    # If local filesystem metadata invalidates the first signature, sign once
    # more. The installed Developer bundle is signed again after the final copy.
    if ! codesign --verify --deep --strict "$bundle" >/dev/null 2>&1; then
        echo "  re-signing after filesystem metadata settled"
        xattr -c -r "$bundle" 2>/dev/null || true
        [[ -d "$nexpad" ]] && codesign_nexpad "$nexpad"
        [[ -f "$helper" ]] && codesign_fan_helper "$helper"
        [[ -f "$adapter" ]] && codesign_now_playing_adapter "$adapter"
        [[ -f "$battery" ]] && codesign_battery_tool "$battery"
        codesign_widgets "$bundle"
        codesign_app "$bundle"
    fi
    [[ -f "$executable" ]] && codesign --verify --strict "$executable"
    [[ -f "$helper" ]] && codesign --verify --strict "$helper"
    [[ -f "$adapter" ]] && codesign --verify --strict "$adapter"
    codesign --verify --deep --strict "$bundle"
}

sign_installed_bundle() {
    local bundle="$1"
    wait_for_install_metadata "$bundle"
    sign_bundle "$bundle"
}

sign_bundle "$STAGE"

process_is_running() {
    local proc="$1"
    if (( ${#proc} > 15 )); then
        pgrep -f "/Contents/MacOS/$proc" >/dev/null 2>&1
    else
        pgrep -x "$proc" >/dev/null 2>&1
    fi
}

stop_process() {
    local proc="$1"
    if (( ${#proc} > 15 )); then
        pkill -f "/Contents/MacOS/$proc" 2>/dev/null || true
    else
        pkill -x "$proc" 2>/dev/null || true
    fi
    for _ in {1..50}; do
        if ! process_is_running "$proc"; then
            return 0
        fi
        sleep 0.1
    done
    echo "✗ $proc is still running — quit it and retry" >&2
    return 1
}

wait_for_install_metadata() {
    local bundle="$1"
    local missing
    for _ in {1..50}; do
        missing=0
        while IFS= read -r file; do
            if ! xattr -p com.apple.provenance "$file" >/dev/null 2>&1; then
                missing=1
                break
            fi
        done < <(find "$bundle/Contents" -type f ! -path "*/_CodeSignature/*")
        if (( missing == 0 )); then
            return 0
        fi
        sleep 0.1
    done
}

mkdir -p "build/stage"
BUILD_STAGE="build/stage/$APP_NAME.app"
rm -rf "$BUILD_STAGE"
ditto --noextattr --noqtn "$STAGE" "$BUILD_STAGE"
xattr -c -r "$BUILD_STAGE" 2>/dev/null || true
if ! codesign --verify --deep --strict "$BUILD_STAGE" >/dev/null 2>&1; then
    if xattr -lr "$BUILD_STAGE" 2>/dev/null | grep -Eq 'com\.apple\.(FinderInfo|ResourceFork|provenance|fileprovider)'; then
        echo "  build/stage copy has local filesystem metadata; temp bundle was verified"
    else
        codesign --verify --deep --strict "$BUILD_STAGE"
    fi
fi
echo "✓ Bundle ready: $BUILD_STAGE"
# Build copies are for checking only. Registered, macOS may open one for a
# nex:// link or a login item and run a second Nex beside the installed one.
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
for copy in build/stage/*.app(N) build/stage/*.app/Contents/Helpers/*.app(N) build/nexpad/Build/Products/Release/Nexpad.app; do
    [[ -d "$copy" ]] && "$LSREGISTER" -u "$(cd "$copy" && pwd -P)" 2>/dev/null || true
done

if (( INSTALL )); then
    echo "▸ Installing into /Applications…"
    was_running=0
    process_is_running "$EXECUTABLE" && was_running=1
    stop_process "$EXECUTABLE"
    # Remove the pre-rename apps so two menu bar items never coexist. Same bundle
    # id, so macOS keeps the granted permissions for the new bundle.
    for legacy in "Nex:Nex"; do
        name="${legacy%%:*}"; proc="${legacy##*:}"
        if [[ -d "/Applications/$name.app" ]]; then
            stop_process "$proc"
            rm -rf "/Applications/$name.app"
            echo "  (legacy $name.app removed)"
        fi
    done
    INSTALL_DEST="/Applications/$APP_NAME.app"
    rm -rf "$INSTALL_DEST"
    ditto --noextattr --noqtn "$STAGE" "$INSTALL_DEST"
    sign_installed_bundle "$INSTALL_DEST"
    echo "✓ Installed: $INSTALL_DEST"
    # An install never leaves the menu bar empty: what was running comes back.
    if (( was_running )); then
        open "$INSTALL_DEST" && echo "✓ Relaunched"
    fi
fi
