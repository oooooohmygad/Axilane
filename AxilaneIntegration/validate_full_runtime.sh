#!/usr/bin/env bash
# Local private evaluation only. No signing, secrets, IPA or release.
set -euo pipefail
if [[ $# -ne 1 || "$1" != "--acknowledge-private-evaluation" ]]; then
  echo "Usage: bash AxilaneIntegration/validate_full_runtime.sh --acknowledge-private-evaluation" >&2
  exit 2
fi
if [[ "$(uname -s)" != Darwin ]]; then
  echo "Full iOS simulator validation requires macOS with Xcode." >&2
  exit 2
fi
for tool in git python3 xcodegen xcodebuild swiftc; do
  command -v "$tool" >/dev/null || { echo "Missing required tool: $tool" >&2; exit 2; }
done
xcodebuild -version
xcrun --sdk iphonesimulator --show-sdk-path >/dev/null
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HEAD_SHA="$(git -C "$ROOT" rev-parse HEAD)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/axilane-validation.XXXXXX")"
HOST="$WORK/Host"
UPSTREAM="$WORK/NinebotDash"
cleanup() {
  git -C "$ROOT" worktree remove --force "$HOST" >/dev/null 2>&1 || true
  rm -rf "$WORK"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
# A detached worktree uses exactly the reviewed commit, not dirty local files.
git -C "$ROOT" worktree add --detach "$HOST" "$HEAD_SHA"
cd "$HOST"
echo "Validating Axilane commit $HEAD_SHA"
PIN="$(python3 -c 'import json; print(json.load(open("AxilaneIntegration/FullRuntimeLock.json"))["commit"])')"
git init -q "$UPSTREAM"
git -C "$UPSTREAM" fetch --depth=1 https://github.com/zyfzsi/NinebotDash.git "$PIN"
git -C "$UPSTREAM" checkout --detach FETCH_HEAD
python3 AxilaneIntegration/verify_product_identity.py
bash AxilaneIntegration/run_portable_contracts.sh
python3 -m py_compile AxilaneIntegration/prepare_full_runtime.py
python3 AxilaneIntegration/prepare_full_runtime.py --upstream "$UPSTREAM" --acknowledge-private-evaluation --verify-source-only
python3 AxilaneIntegration/prepare_full_runtime.py --upstream "$UPSTREAM" --acknowledge-private-evaluation
git diff --exit-code -- JiheDrive/Info.plist JiheDriveWidget/Info.plist JiheDrive/JiheDrive.entitlements JiheDriveWidget/JiheDriveWidget.entitlements
python3 AxilaneIntegration/verify_product_identity.py
xcodebuild -project Axilane.xcodeproj -scheme Axilane -configuration Debug \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath "$WORK/Build" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
python3 AxilaneIntegration/prepare_full_runtime.py \
  --verify-built-app "$WORK/Build/Build/Products/Debug-iphonesimulator/Axilane.app" \
  --acknowledge-private-evaluation
echo "PASS: source closure, portable host contracts, simulator compile and bundled resources at $HEAD_SHA."
echo "Not a signed build, MFi validation, UI/device test or release."
