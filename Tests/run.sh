#!/bin/sh
# SPDX-License-Identifier: MIT
# Run from the source tree. Only the test binary is executed.
set -eu
cd "$(dirname "$0")/.."
app=${1:-"build/Acrobat 离线启动.app"}
tmp=$(mktemp -d "${TMPDIR:-/tmp}/offline-pdf-test.XXXXXXXX")
trap 'rm -f "$tmp/probe"; rmdir "$tmp"' EXIT

xcrun clang -fobjc-arc -framework Cocoa Tests/Loopback.m -o "$tmp/probe"
"$tmp/probe"

if [ "$#" -eq 0 ] && [ ! -d "$app" ]; then
    echo "SKIP  App not built. Run again after building to verify the bundle."
    exit 0
fi
exe=$(/usr/bin/plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist")
if [ "$exe" != OfflinePDF ] || [ ! -x "$app/Contents/MacOS/$exe" ]; then
    echo "FAIL  Expected the OfflinePDF executable in the launcher bundle." >&2
    exit 1
fi
/usr/bin/codesign --verify --strict --deep "$app"
echo "PASS  Launcher executable and code signature"
