#!/bin/zsh
# 重新編譯 LocationPilot 並安裝到「應用程式」資料夾
set -e
cd "$(dirname "$0")/.."
xcodebuild -project LocationPilot.xcodeproj -scheme LocationPilot -configuration Release \
  -destination 'platform=macOS' -derivedDataPath build build -quiet
pkill -x LocationPilot 2>/dev/null || true
rm -rf /Applications/LocationPilot.app
ditto build/Build/Products/Release/LocationPilot.app /Applications/LocationPilot.app
open /Applications/LocationPilot.app
echo "已安裝到 /Applications/LocationPilot.app"
