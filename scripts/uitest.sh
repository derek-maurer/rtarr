#!/usr/bin/env bash
# Runs the RTarr unit tests and the end-to-end UI smoke test against live Rotten Tomatoes
# and the local mock Sonarr/Radarr server (tools/mock_arr_server.py on 127.0.0.1:8787).
# Screenshots from the UI test land in build/ui-screenshots/.
set -euo pipefail
cd "$(dirname "$0")/.."

SIM_NAME="${SIM_NAME:-iPhone 18 Pro}"
DEST="platform=iOS Simulator,name=${SIM_NAME}"
RESULT="build/TestResults.xcresult"
SHOTS="build/ui-screenshots"

python3 tools/mock_arr_server.py 8787 &
MOCK_PID=$!
trap 'kill "${MOCK_PID}" 2>/dev/null || true' EXIT
sleep 0.5

rm -rf "${RESULT}" "${SHOTS}"
xcodebuild test \
  -project RTarr.xcodeproj -scheme RTarr -destination "${DEST}" \
  -derivedDataPath build/DerivedData \
  -resultBundlePath "${RESULT}"

mkdir -p "${SHOTS}/raw"
xcrun xcresulttool export attachments --path "${RESULT}" --output-path "${SHOTS}/raw" >/dev/null
python3 - "${SHOTS}" <<'PY'
import json, os, shutil, sys
out = sys.argv[1]
manifest = json.load(open(os.path.join(out, "raw", "manifest.json")))
for suite in manifest:
    for attachment in suite["attachments"]:
        name = attachment["suggestedHumanReadableName"]
        if name[:2].isdigit() and attachment["exportedFileName"].endswith(".png"):
            shutil.copy(
                os.path.join(out, "raw", attachment["exportedFileName"]),
                os.path.join(out, name.split("_0_")[0] + ".png"),
            )
PY
rm -rf "${SHOTS}/raw"
echo "Screenshots: ${SHOTS}"
