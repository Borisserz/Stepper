#!/usr/bin/env bash
set -euo pipefail

# Runs StepperTests on an iOS Simulator.
# If the watchOS Simulator runtime isn't installed locally/in CI, temporarily
# strips the embedded Watch build phase & dependency during the test run and
# guarantees restoring project.pbxproj cleanly on exit.

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
DEST="${1:-platform=iOS Simulator,name=iPhone 17 Pro}"
if [ "$#" -gt 0 ]; then
  shift
fi
PROJECT="Stepper.xcodeproj"
PBXPROJ="${PROJECT}/project.pbxproj"

HAS_WATCH_SIM=0
if xcodebuild -project "$PROJECT" -scheme StepperWatch -showdestinations 2>/dev/null \
  | grep -q "platform:watchOS Simulator,.*OS:"; then
  HAS_WATCH_SIM=1
fi

BACKUP=""
cleanup() {
  if [ -n "$BACKUP" ] && [ -f "$BACKUP" ]; then
    cp "$BACKUP" "$PBXPROJ"
    rm -f "$BACKUP"
  fi
}
trap cleanup EXIT

if [ "$HAS_WATCH_SIM" -eq 0 ]; then
  echo "[test-ios-sim] watchOS Simulator runtime not installed — temporarily bypassing Embed Watch Content for iOS tests."
  BACKUP="$(mktemp)"
  cp "$PBXPROJ" "$BACKUP"
  python3 - "$PBXPROJ" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
text = p.read_text(encoding="utf-8")
text = text.replace("\t\t\t\tWA7C00042F96DD2100D5E779 /* Embed Watch Content */,\n", "")
text = text.replace("\t\t\t\tWA7C00082F96DD2100D5E779 /* PBXTargetDependency */,\n", "")
p.write_text(text, encoding="utf-8")
PY
fi

xcodebuild test \
  -project "$PROJECT" \
  -scheme Stepper \
  -configuration Debug \
  -destination "$DEST" \
  -only-testing:StepperTests \
  -parallel-testing-enabled NO \
  -skipPackagePluginValidation \
  -skipMacroValidation \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  DEVELOPMENT_TEAM="" \
  "$@"
