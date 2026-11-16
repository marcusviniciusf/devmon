#!/bin/bash
# Builds DevMon.app (release) into ./build.
#   --install  also copies it to ~/Applications
#   --zip      also writes build/DevMon.zip (what the Homebrew cask installs)
#   --dmg      also writes build/DevMon.dmg (drag-to-Applications disk image)
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/DevMon"

APP="build/DevMon.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/DevMon"
cp Support/Info.plist "$APP/Contents/Info.plist"
cp Support/AppIcon.icns "$APP/Contents/Resources/"
# UI strings: en, pt-BR, es. The app follows the Mac's language unless overridden in its menu.
cp -R Support/Localization/*.lproj "$APP/Contents/Resources/"

# Ad-hoc signature so macOS accepts the bundle locally.
codesign --force --sign - "$APP" >/dev/null
echo "Built $APP"

for arg in "$@"; do
  case "$arg" in
    --install)
      mkdir -p ~/Applications
      rm -rf ~/Applications/DevMon.app
      cp -R "$APP" ~/Applications/
      echo "Installed ~/Applications/DevMon.app"
      ;;
    --zip)
      rm -f build/DevMon.zip
      ditto -c -k --keepParent "$APP" build/DevMon.zip
      echo "Wrote build/DevMon.zip"
      ;;
    --dmg)
      STAGE="$(mktemp -d)"
      cp -R "$APP" "$STAGE/"
      ln -s /Applications "$STAGE/Applications"
      rm -f build/DevMon.dmg
      hdiutil create -quiet -volname DevMon -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov build/DevMon.dmg
      rm -rf "$STAGE"
      echo "Wrote build/DevMon.dmg"
      ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done
