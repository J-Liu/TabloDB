#!/bin/bash
# clean.sh
# Cleans build artifacts for TabloDB (keeps .build/checkouts, repositories, artifacts for Sparkle etc.)
# Usage: ./clean.sh

set -euo pipefail

APP_NAME="TabloDB"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT_DIR"

echo "==> Cleaning build artifacts..."

# Remove .app bundle
APP_BUNDLE="${ROOT_DIR}/${APP_NAME}.app"
if [ -d "$APP_BUNDLE" ]; then
    rm -rf "$APP_BUNDLE"
    echo "    Removed ${APP_NAME}.app"
fi

# Clean Swift build artifacts (keep downloaded dependencies)
if [ -d ".build" ]; then
    echo "    Cleaning build products in .build/"
    rm -rf .build/debug 2>/dev/null || true
    rm -rf .build/release 2>/dev/null || true
    rm -rf .build/plugins 2>/dev/null || true
    rm -rf .build/arm64-apple-macosx 2>/dev/null || true
    # Keep: .build/checkouts, .build/repositories, .build/artifacts (Sparkle etc.)
fi

# Remove zip files
rm -f "${APP_NAME}"-*.zip 2>/dev/null || true

echo ""
echo "==> Done. Run ./build.sh to rebuild."
