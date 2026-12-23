#!/bin/zsh
set -eu
cd "${0:A:h}"
if ! xcodebuild -version >/dev/null 2>&1; then
  echo "Install Xcode, open it once, and select it in Xcode Settings → Locations."
  exit 1
fi
echo "Building Dimmer Mac for this Apple silicon Mac…"
xcodebuild -quiet -project Dimmer.xcodeproj -scheme DimmerMac -configuration Release \
  -destination "platform=macOS,arch=arm64" -derivedDataPath "$PWD/.build" \
  CODE_SIGN_IDENTITY="-" DEVELOPMENT_TEAM="" CODE_SIGN_STYLE=Manual build
app="$PWD/.build/Build/Products/Release/Dimmer Mac.app"
/usr/bin/codesign --verify --deep --strict "$app"
echo "Built $app"
if [[ ${1:-} != "--check" ]]; then
  /usr/bin/open -R "$app"
  echo "Move Dimmer Mac to Applications and open it. Click Add web app."
fi
