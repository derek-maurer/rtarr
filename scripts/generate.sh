#!/usr/bin/env bash
# Generates RTarr.xcodeproj from project.yml.
# Loads local overrides from .env.local (gitignored) first — e.g. RTARR_TEAM_ID=XXXXXXXXXX
# so on-device signing uses your Apple Developer team without putting it in the repo.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ -f .env.local ]; then
  set -a
  # shellcheck disable=SC1091
  . ./.env.local
  set +a
fi
exec xcodegen generate "$@"
