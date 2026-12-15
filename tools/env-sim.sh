#!/usr/bin/env bash
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  echo "Source this file: source tools/env-sim.sh" >&2
  exit 1
fi
export PATH="$HOME/ttsetup/oss-cad-suite/bin:$PATH"
export PDK_ROOT="${PDK_ROOT:-$HOME/ttsetup/pdk}"
export PDK="${PDK:-ihp-sg13cmos5l}"
