#!/bin/sh
# Renders every surface offscreen and builds one contact sheet per theme.
# Usage: Tools/snapshot-gallery.sh [out-dir] [pages]   (pages: comma list, "all" for every Settings page)
set -eu
OUT="${1:-build/gallery}"
PAGES="${2:-general}"
APP="build/stage/Nex (Developer).app/Contents/MacOS/NexDeveloper"
[ -x "$APP" ] || APP="/Applications/Nex.app/Contents/MacOS/Nex"
if [ "$PAGES" = all ]; then
    PAGES="general,features,energy,monitor,displays,mouse,switcher,keyDebounce,keyRemap,superKey,passwords,cutPaste,autoQuit,quitProtection,cleaner,uninstaller,urlCleaner,homebrew,appUpdates,media,clipboard,windowLayout,shelf,quickTools,textSnippets,screenshot,radialMenu,commandBar,killProcess,shortcuts,advanced,about,support,desktop,notch,quickSwitch,keySounds,batteryCare,edgeRail,layout,dictation,pip"
fi
rm -rf "$OUT" && mkdir -p "$OUT"
NEX_SNAPSHOT_PAGES="$PAGES" "$APP" --snapshot "$OUT" &
pid=$!
# A hung render (a blocked system call) must not hang the script.
i=0
while kill -0 "$pid" 2>/dev/null && [ "$i" -lt 1500 ]; do sleep 1; i=$((i + 1)); done
kill "$pid" 2>/dev/null || true
# One page with every render, dark beside light, for a side by side look.
{
    echo '<!doctype html><meta charset=utf-8><title>Nex gallery</title>'
    echo '<style>body{background:#111;color:#ddd;font:13px -apple-system;margin:24px}'
    echo 'figure{display:inline-block;margin:0 16px 24px 0;vertical-align:top}img{max-width:560px;border-radius:8px}</style>'
    for f in "$OUT"/*.png; do
        n=$(basename "$f")
        echo "<figure><img src=\"$n\"><figcaption>$n</figcaption></figure>"
    done
} > "$OUT/index.html"
echo "Gallery: $OUT"
