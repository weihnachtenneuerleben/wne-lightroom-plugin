#!/bin/sh
# Tests der schwebenden Leiste, nur auf dem Mac: sh test/panel_test.sh [Bilderordner]
set -e
cd "$(dirname "$0")/.."
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
swiftc -swift-version 5 -o "$TMP/test" panel/Bridge.swift panel/PanelView.swift panel/FloatingPanel.swift panel/Stacking.swift panel/Shortcut.swift test/panel/main.swift
"$TMP/test" "$@"
