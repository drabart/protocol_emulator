#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source tools/env-asic.sh
./tt/tt_tool.py --pdk "$PDK" --create-user-config
./tt/tt_tool.py --pdk "$PDK" --harden
./tt/tt_tool.py --pdk "$PDK" --print-warnings
