#!/bin/bash
set -euo pipefail

source_dir="$(cd "$(dirname "$0")" && pwd)"
mode="${1:-}"
app="${1:-$source_dir/../Reborn Printer.app}"
if [[ "$mode" == "--universal" ]]; then app="${2:-$source_dir/../Reborn Printer.app}"; fi
build_dir="$(mktemp -d)"
trap 'rm -rf "$build_dir"' EXIT

arch="$(uname -m)"
module_cache="${DUPLEX_MODULE_CACHE:-$build_dir/cache}"
overlay="${DUPLEX_SWIFT_OVERLAY:-}"
snapshots="${2:-}"
swift_include=/Library/Developer/CommandLineTools/usr/include/swift
if [[ -z "$overlay" && "$(xcode-select -p)" == "/Library/Developer/CommandLineTools" &&
      -f "$swift_include/module.modulemap" && -f "$swift_include/bridging.modulemap" ]] &&
   diff -q <(sed '/^\/\//d' "$swift_include/module.modulemap") \
           <(sed '/^\/\//d' "$swift_include/bridging.modulemap") >/dev/null; then
    # Some CLT upgrades leave two identical SwiftBridging declarations.
    # Hide the legacy declaration for this build using a virtual file.
    overlay="$build_dir/swift-overlay.json"
    touch "$build_dir/empty.modulemap"
    cat > "$overlay" <<OVERLAY
{"version":0,"use-external-names":false,"roots":[{"type":"file","name":"$swift_include/module.modulemap","external-contents":"$build_dir/empty.modulemap"}]}
OVERLAY
fi

set --
if [[ -n "$overlay" ]]; then
    set -- -vfsoverlay "$overlay" -Xcc -ivfsoverlay -Xcc "$overlay"
fi
compile() {
    xcrun swiftc -target "$arch-apple-macosx13.0" -module-cache-path "$module_cache" "$@"
}
if [[ "$app" != /* ]]; then app="$PWD/$app"; fi
cd "$source_dir"
if [[ "$mode" == "--layout" ]]; then
    compile "$@" -parse-as-library Tests/WebLayout.swift -o "$build_dir/layout"
    if [[ -n "$snapshots" ]]; then "$build_dir/layout" "$snapshots"; else "$build_dir/layout"; fi
    exit
fi
if [[ "$mode" == "--samples" ]]; then
    compile "$@" Tools/Sample.swift -o "$build_dir/sample"
    "$build_dir/sample"
    compile "$@" Tools/Social.swift -o "$build_dir/social"
    "$build_dir/social"
    exit
fi
if [[ "$mode" == "--icon" ]]; then
    mkdir "$build_dir/AppIcon.iconset"
    compile "$@" Tools/Icon.swift -o "$build_dir/icon"
    "$build_dir/icon" "$build_dir/AppIcon.iconset" "$source_dir/AppIcon.icns"
    cp "$build_dir/AppIcon.iconset/Printer.png" Resources/Printer.png
    mkdir -p ../../docs
    cp "$build_dir/AppIcon.iconset/icon_512x512@2x.png" ../../docs/Icon.png
    compile "$@" Tools/Social.swift -o "$build_dir/social"
    "$build_dir/social"
    exit
fi
set -- "$@" -import-objc-header "$source_dir/Native.h" -lcups -framework IOKit
if [[ "$mode" == "--screens" ]]; then
    mkdir -p "$snapshots"
    xcrun clang -arch "$arch" -mmacosx-version-min=13.0 -fobjc-arc -c Glass.m -o "$build_dir/Glass.o"
    compile "$@" -D SCREEN_TEST ./*.swift Tests/MacLayout.swift "$build_dir/Glass.o" -o "$build_dir/screens"
    cp Resources/Printer.png "$build_dir/Printer.png"
    "$build_dir/screens" "$snapshots" -uiLanguage zh
    mkdir -p "$snapshots/en"
    "$build_dir/screens" "$snapshots/en" -uiLanguage en
    exit
fi
if [[ "$mode" == "--test" || "$mode" == "--loopback" ]]; then
    compile "$@" Tests/PrintPlanTests.swift PrintPlan.swift Local.swift -o "$build_dir/plans"
    "$build_dir/plans"
    compile "$@" Tests/SmartPrintTests.swift Local.swift PrintPlan.swift Jobs.swift PrinterCapabilities.swift Duplex.swift WordImporter.swift DocumentStack.swift PrintModel.swift -o "$build_dir/smart"
    "$build_dir/smart"
    compile "$@" Tests/BridgeTests.swift Tests/WebCopies.swift Tests/ColorTests.swift Tests/DuplexTests.swift Tests/DeviceTests.swift Diagnostics.swift Local.swift PrintPlan.swift HTTP.swift Jobs.swift PrinterCapabilities.swift Duplex.swift AirPrint.swift Raster.swift Bonjour.swift -o "$build_dir/bridge"
    "$build_dir/bridge"
    if command -v node >/dev/null && node -e 'process.exit(Number(process.versions.node.split(".")[0]) >= 18 ? 0 : 1)'; then
        node Tests/WebColor.mjs
    fi
    if [[ "$mode" == "--loopback" ]]; then
        bash Tests/Loopback.sh "$build_dir/bridge"
        bash Tests/Loopback.sh "$build_dir/bridge" --color
    fi
    exit
fi
bundle="$build_dir/Reborn Printer.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp Info.plist "$bundle/Contents/"
cp AppIcon.icns WordToPDF.applescript "$bundle/Contents/Resources/"
ditto Resources "$bundle/Contents/Resources"
cp ../../LICENSE ../../THIRD_PARTY_NOTICES.md "$bundle/Contents/Resources/"
ditto ../../Notices "$bundle/Contents/Resources/Notices"
binary="$bundle/Contents/MacOS/RebornPrinter"
build_arch() {
    xcrun clang -arch "$arch" -mmacosx-version-min=13.0 -fobjc-arc -c Glass.m -o "$build_dir/Glass-$arch.o"
    compile "$@" -O -whole-module-optimization ./*.swift "$build_dir/Glass-$arch.o" -o "$build_dir/RebornPrinter-$arch"
}
if [[ "$mode" == "--universal" ]]; then
    for arch in arm64 x86_64; do build_arch "$@"; done
    xcrun lipo -create "$build_dir/RebornPrinter-arm64" "$build_dir/RebornPrinter-x86_64" -output "$binary"
else
    build_arch "$@"
    cp "$build_dir/RebornPrinter-$arch" "$binary"
fi
codesign --sign - "$bundle"
ditto "$bundle" "$app"
codesign --verify --deep --strict "$app"
