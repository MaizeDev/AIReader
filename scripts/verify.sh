#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "xcodegen is required. Install it with: brew install xcodegen" >&2
  exit 1
fi

xcodegen generate

# 1. 构建 iOS Simulator 目标
echo "==> Building iOS Simulator target"
xcodebuild -quiet \
  -project AIReader.xcodeproj \
  -scheme AIReader \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO \
  build

# 2. 运行单元测试
echo "==> Running unit tests"
xcodebuild -quiet \
  -project AIReader.xcodeproj \
  -scheme AIReader \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro Max,OS=26.5' \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO \
  test

echo "==> All checks passed"
