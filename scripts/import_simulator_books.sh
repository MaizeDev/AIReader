#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BOOKS_DIR="${AI_READER_BOOKS_DIR:-/Users/Shared/books}"
BUNDLE_ID="com.maizedev.aireader"
DERIVED_DATA="$ROOT_DIR/build/SimulatorBookImport"

if [[ ! -d "$BOOKS_DIR" ]]; then
  echo "Book folder not found: $BOOKS_DIR" >&2
  exit 1
fi

BOOK_COUNT="$(find "$BOOKS_DIR" -maxdepth 1 -type f \( -iname '*.epub' -o -iname '*.pdf' -o -iname '*.txt' \) -print | wc -l | tr -d ' ')"
if [[ "$BOOK_COUNT" -eq 0 ]]; then
  echo "No EPUB, PDF, or TXT files found in: $BOOKS_DIR" >&2
  exit 1
fi

if [[ -n "${SIMULATOR_UDID:-}" ]]; then
  DEVICE_ID="$SIMULATOR_UDID"
else
  DEVICE_IDS="$(xcrun simctl list devices booted -j | python3 -c '
import json, sys
for runtime, devices in json.load(sys.stdin)["devices"].items():
    if "iOS" not in runtime:
        continue
    for device in devices:
        if device.get("state") == "Booted" and device.get("isAvailable", True):
            print(device["udid"])
')"
  if [[ "$(printf '%s\n' "$DEVICE_IDS" | sed '/^$/d' | wc -l | tr -d ' ')" -ne 1 ]]; then
    echo "Boot exactly one iOS simulator, or set SIMULATOR_UDID." >&2
    exit 1
  fi
  DEVICE_ID="$DEVICE_IDS"
fi

cd "$ROOT_DIR"
xcodegen generate
xcodebuild -quiet \
  -project AIReader.xcodeproj \
  -scheme AIReader \
  -destination "platform=iOS Simulator,id=$DEVICE_ID" \
  -derivedDataPath "$DERIVED_DATA" \
  CODE_SIGNING_ALLOWED=NO \
  build

APP_PATH="$DERIVED_DATA/Build/Products/Debug-iphonesimulator/AIReader.app"
xcrun simctl install "$DEVICE_ID" "$APP_PATH"
APP_CONTAINER="$(xcrun simctl get_app_container "$DEVICE_ID" "$BUNDLE_ID" data)"
IMPORT_DIR="$APP_CONTAINER/Library/Caches/AIReaderSimulatorImport"
rm -rf "$IMPORT_DIR"
mkdir -p "$IMPORT_DIR"
while IFS= read -r file; do
  cp "$file" "$IMPORT_DIR/"
done < <(find "$BOOKS_DIR" -maxdepth 1 -type f \( -iname '*.epub' -o -iname '*.pdf' -o -iname '*.txt' \) -print | sort)

xcrun simctl terminate "$DEVICE_ID" "$BUNDLE_ID" >/dev/null 2>&1 || true
xcrun simctl launch "$DEVICE_ID" "$BUNDLE_ID" -AIReaderImportBooks "$IMPORT_DIR"
printf 'Started simulator import for %s books from %s\n' "$BOOK_COUNT" "$BOOKS_DIR"
