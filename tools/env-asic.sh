#!/usr/bin/env bash
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  echo "Source this file: source tools/env-asic.sh" >&2
  exit 1
fi
export TTSETUP="${TTSETUP:-/opt/ttsetup}"
export PATH="$TTSETUP/venv/bin:$TTSETUP/oss-cad-suite/bin:$PATH"
export PDK_ROOT="${PDK_ROOT:-$TTSETUP/pdk}"
export PDK="${PDK:-ihp-sg13cmos5l}"
export LIBRELANE_CONTAINER_ENGINE="$(command -v docker)"
if [ -z "$LIBRELANE_CONTAINER_ENGINE" ]; then
  echo "docker not found in PATH" >&2
elif ! docker info >/dev/null 2>&1; then
  echo "Docker is not accessible; ensure docker.service is running and your user is in the docker group (newgrp docker)." >&2
fi
