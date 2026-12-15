#!/usr/bin/env bash
export PATH="$HOME/ttsetup/venv/bin:$HOME/ttsetup/oss-cad-suite/bin:$PATH"
export PDK_ROOT="${PDK_ROOT:-$HOME/ttsetup/pdk}"
export PDK="${PDK:-ihp-sg13cmos5l}"
export LIBRELANE_CONTAINER_ENGINE="$(command -v docker)"
