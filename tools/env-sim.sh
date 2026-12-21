#!/usr/bin/env bash
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  echo "Source this file: source tools/env-sim.sh" >&2
  exit 1
fi
export TTSETUP="${TTSETUP:-/opt/ttsetup}"
export PATH="$TTSETUP/oss-cad-suite/bin:$PATH"
export PDK_ROOT="${PDK_ROOT:-$TTSETUP/pdk}"
export PDK="${PDK:-ihp-sg13cmos5l}"
