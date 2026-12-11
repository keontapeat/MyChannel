#!/usr/bin/env bash
# Archive MyChannel for App Store / TestFlight upload (run on your Mac with Xcode signing).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SCHEME="MyChannel"
ARCHIVE_PATH="$ROOT/build/MyChannel.xcarchive"
EXPORT_PATH="$ROOT/build/AppStoreExport"

echo "🛡️  Preflight..."
"$ROOT/scripts/appstore-preflight.sh" --skip-build

echo "📦 Archiving (Release, generic iOS)..."
rm -rf "$ARCHIVE_PATH" "$EXPORT_PATH"
mkdir -p "$ROOT/build"

xcodebuild \
  -project MyChannel.xcodeproj \
  -scheme "$SCHEME" \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE_PATH" \
  archive

echo "✅ Archive: $ARCHIVE_PATH"
echo ""
echo "Next in Xcode: Window → Organizer → Distribute App → App Store Connect"
echo "Or export IPA:"
echo "  xcodebuild -exportArchive -archivePath \"$ARCHIVE_PATH\" -exportPath \"$EXPORT_PATH\" -exportOptionsPlist ExportOptions.plist"
