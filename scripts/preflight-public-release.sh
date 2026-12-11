#!/usr/bin/env bash
set -euo pipefail

# The local preflight and public package run the same fixture dependencies first.
# A native green result alone cannot qualify a broken packaging fixture.
root=$(cd "$(dirname "$0")/.." && pwd)
python3 "$root/scripts/test-release-toolchain.py"
python3 "$root/scripts/test-release-signing.py"
exec bash "$root/scripts/test-public-release.sh" "$@"
