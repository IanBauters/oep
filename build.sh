#!/bin/bash
# Builds OEP Studio.app with the Command Line Tools only (no Xcode) and installs it in /Applications.
#
#   ./build.sh                 build + install into /Applications (macOS asks for an administrator)
#   ./build.sh --no-install    only build; the app ends up in ./build/OEP Studio.app
#   ./build.sh --test          run the OEPKit tests
set -euo pipefail

APP="OEP Studio"
EXE="OEPStudio"
cd "$(dirname "$0")"

if ! command -v swift >/dev/null 2>&1; then
    echo "Swift isn't available. Install the Command Line Tools first:  xcode-select --install"
    exit 1
fi

if [[ "${1:-}" == "--test" ]]; then
    swift test
    exit 0
fi

echo "> Compiling (release)..."
swift build -c release --product "${EXE}"
swift build -c release --product oeptool

BIN_DIR="$(swift build -c release --show-bin-path)"
BUNDLE="build/${APP}.app"

echo "> Assembling ${BUNDLE}..."
rm -rf "${BUNDLE}"
mkdir -p "${BUNDLE}/Contents/MacOS" "${BUNDLE}/Contents/Resources"
cp "${BIN_DIR}/${EXE}" "${BUNDLE}/Contents/MacOS/${EXE}"
cp "${BIN_DIR}/oeptool" "${BUNDLE}/Contents/MacOS/oeptool"
cp Resources/Info.plist "${BUNDLE}/Contents/Info.plist"
if [[ -n "${OEP_BUILD:-}" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${OEP_BUILD}" "${BUNDLE}/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString 0.1.${OEP_BUILD}" "${BUNDLE}/Contents/Info.plist"
fi
iconutil -c icns Resources/AppIcon.iconset -o "${BUNDLE}/Contents/Resources/AppIcon.icns"

echo "> Signing (ad-hoc, for this Mac)..."
codesign --force --sign - --timestamp=none "${BUNDLE}/Contents/MacOS/oeptool"
codesign --force --sign - --timestamp=none "${BUNDLE}"

if [[ "${1:-}" == "--no-install" ]]; then
    echo "OK: Built ${PWD}/${BUNDLE}"
    exit 0
fi

echo "> Installing to /Applications (macOS will ask for an administrator)..."
SRC="${PWD}/${BUNDLE}"
osascript - "${SRC}" <<'APPLESCRIPT'
on run argv
    set src to item 1 of argv
    do shell script "pkill -x OEPStudio || true; rm -rf '/Applications/OEP Studio.app' && ditto " & quoted form of src & " '/Applications/OEP Studio.app'" with administrator privileges
end run
APPLESCRIPT

echo "OK: Installed /Applications/${APP}.app"
open "/Applications/${APP}.app"
