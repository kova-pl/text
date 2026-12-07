#!/usr/bin/env bash
# Standalone acceptance suite for the vendored Unicode 16.0.0 pipeline.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
export PYTHONDONTWRITEBYTECODE=1
exec python3 -B "$SCRIPT_DIR/run_tests.py" "$@"
