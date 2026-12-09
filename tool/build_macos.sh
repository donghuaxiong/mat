#!/bin/zsh
# Build the macOS app when the calling shell is already sandboxed.
#
# WorkBuddy's agent shell runs inside a seatbelt profile that forbids nested
# sandbox_apply, so SwiftPM cannot evaluate package manifests and xcodebuild
# fails with "sandbox-exec: sandbox_apply: Operation not permitted".
# The project therefore uses CocoaPods (macos/Podfile) and this script keeps
# FLUTTER_SWIFT_PACKAGE_MANAGER off so the tooling never re-adds the SPM
# integration to Runner.xcodeproj.
set -euo pipefail
cd "$(dirname "$0")/.."
export FLUTTER_SWIFT_PACKAGE_MANAGER=false
exec flutter build macos "$@"
