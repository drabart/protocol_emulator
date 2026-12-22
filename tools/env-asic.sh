#!/usr/bin/env bash
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  echo "Source this file: source tools/env-asic.sh" >&2
  exit 1
fi

export TTSETUP="${TTSETUP:-/opt/ttsetup}"
export PATH="$TTSETUP/venv/bin:$TTSETUP/oss-cad-suite/bin:$PATH"
export PDK_ROOT="${PDK_ROOT:-$TTSETUP/pdk}"
export PDK="${PDK:-ihp-sg13cmos5l}"

# Python wheels such as klayout are built for conventional Linux library
# locations. NixOS keeps these libraries in the Nix store, so expose the
# required runtime directories to the ASIC Python process.
prepend_nix_runtime_dir() {
  local nix_runtime_dir="$1"
  [ -d "$nix_runtime_dir" ] || return 0
  case ":${LD_LIBRARY_PATH:-}:" in
    *":$nix_runtime_dir:"*) ;;
    *) export LD_LIBRARY_PATH="$nix_runtime_dir${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" ;;
  esac
}

if command -v gcc >/dev/null 2>&1; then
  for nix_runtime_library in libstdc++.so.6 libgcc_s.so.1; do
    nix_runtime_path="$(gcc -print-file-name="$nix_runtime_library" 2>/dev/null || true)"
    [ -f "$nix_runtime_path" ] && prepend_nix_runtime_dir "$(dirname "$nix_runtime_path")"
  done
fi

if command -v nix >/dev/null 2>&1; then
  for nix_runtime_package in nixpkgs#zlib nixpkgs#expat nixpkgs#cairo; do
    nix_runtime_root="$(nix eval --raw "$nix_runtime_package" 2>/dev/null || true)"
    [ -n "$nix_runtime_root" ] && prepend_nix_runtime_dir "$nix_runtime_root/lib"
  done
fi

export LIBRELANE_CONTAINER_ENGINE="$(command -v docker)"
if [ -z "$LIBRELANE_CONTAINER_ENGINE" ]; then
  echo "docker not found in PATH" >&2
elif ! docker info >/dev/null 2>&1; then
  echo "Docker is not accessible; ensure docker.service is running and your user is in the docker group (newgrp docker)." >&2
fi
