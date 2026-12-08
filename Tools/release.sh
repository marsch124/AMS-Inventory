#!/bin/bash
# Archives and uploads AMS Inventory to TestFlight from this Mac (iPhone + iPad only).   Tools/release.sh <build number>
# Needs three values from the environment, kept privately outside this public repository:
#   ASC_KEY_PATH  the App Store Connect key file (.p8)
#   ASC_KEY_ID    that key's id
#   ASC_PY        the private helper script whose issuer() returns the issuer id
# Afterwards check the app's buildUploads in App Store Connect for Apple's verdict.
set -e
cd "$(dirname "$0")/.."
BUILD="${1:?build number, e.g. 1}"
missing=""
for v in ASC_KEY_PATH ASC_KEY_ID ASC_PY; do [ -n "${!v}" ] || missing="$missing $v"; done
if [ -n "$missing" ]; then
  echo "release.sh: set these in the environment first:$missing" >&2
  echo "  (the key file path, the key id and the helper script are kept privately, not in this repository)" >&2
  exit 1
fi
[ -f "$ASC_KEY_PATH" ] || { echo "release.sh: ASC_KEY_PATH does not point to a file" >&2; exit 1; }
[ -f "$ASC_PY" ] || { echo "release.sh: ASC_PY does not point to a file" >&2; exit 1; }
KEY="$ASC_KEY_PATH"
KEY_ID="$ASC_KEY_ID"
ISSUER=$(ASC="$ASC_PY" python3 -c "import importlib.util,os,sys; s=importlib.util.spec_from_file_location('asc',os.environ['ASC']); m=importlib.util.module_from_spec(s); sys.argv=['x']; s.loader.exec_module(m); print(m.issuer())")
OUT="${TMPDIR:-/tmp}/AMSInventory-release"; mkdir -p "$OUT"
xcodegen generate >/dev/null
one() {   # one <name> <destination>
  echo "== archive $1 build $BUILD"
  # Always from nothing: a build folder left from the last release once kept a NEW file out of the app.
  rm -rf "${OUT:?}/dd-$1" "${OUT:?}/$1.xcarchive"
  xcodebuild archive -project AMSInventory.xcodeproj -scheme AMSInventory -destination "$2" \
    -archivePath "$OUT/$1.xcarchive" -derivedDataPath "$OUT/dd-$1" CURRENT_PROJECT_VERSION="$BUILD" \
    -allowProvisioningUpdates -authenticationKeyPath "$KEY" -authenticationKeyID "$KEY_ID" -authenticationKeyIssuerID "$ISSUER" \
    2>&1 | grep -E "error:|warning: .*provision|ARCHIVE (SUCCEEDED|FAILED)" | sort -u
  echo "== upload $1"
  rm -rf "${OUT:?}/export-$1"
  xcodebuild -exportArchive -archivePath "$OUT/$1.xcarchive" -exportOptionsPlist Tools/ExportOptions.plist -exportPath "$OUT/export-$1" \
    -allowProvisioningUpdates -authenticationKeyPath "$KEY" -authenticationKeyID "$KEY_ID" -authenticationKeyIssuerID "$ISSUER" \
    2>&1 | tee "$OUT/export-$1.log" | grep -E "error:|EXPORT (SUCCEEDED|FAILED)|Upload" | sort -u
  # A refused upload must stop the script with a failure (0.5: the Mac upload was refused once and the script still ended "fine").
  grep -q "Upload succeeded" "$OUT/export-$1.log" || { echo "release.sh: the $1 upload did NOT succeed — run Tools/release.sh $BUILD again" >&2; exit 1; }
}
one ios "generic/platform=iOS"
