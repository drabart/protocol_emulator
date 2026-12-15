#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source tools/env-sim.sh
cd test
make -B "$@"
