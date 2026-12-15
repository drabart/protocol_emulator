#!/usr/bin/env bash
export PATH="$HOME/ttsetup/venv/bin:$HOME/ttsetup/oss-cad-suite/bin:$PATH"
export PDK_ROOT="${PDK_ROOT:-$HOME/ttsetup/pdk}"
export PDK="${PDK:-ihp-sg13cmos5l}"
if [ -z "${LIBRELANE_CONTAINER_ENGINE:-}" ]; then
  if command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    export LIBRELANE_CONTAINER_ENGINE="$(command -v docker)"
  elif command -v podman >/dev/null 2>&1; then
    export LIBRELANE_CONTAINER_ENGINE="$(command -v podman)"
  fi
fi
