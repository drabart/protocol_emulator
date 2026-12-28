#!/usr/bin/env bash
# tools/size.sh - quick synthesized size estimate (no place & route).
#
# Usage:
#   ./tools/size.sh                 # synthesize src/ and report cells + area
#   ./tools/size.sh --stat FILE     # report on an existing Yosys stat JSON
#
set -euo pipefail
cd "$(dirname "$0")/.."

STAT_JSON=""
while [ $# -gt 0 ]; do
  case "$1" in
    --stat)
      STAT_JSON="${2:?--stat needs a file}"
      shift 2
      ;;
    -h|--help)
      sed -n '2,8p' "$0"
      exit 0
      ;;
    *)
      echo "unknown option: $1" >&2
      exit 2
      ;;
  esac
done

: "${PDK_ROOT:=/opt/ttsetup/pdk}"
: "${PDK:=ihp-sg13cmos5l}"
export PDK_ROOT PDK

find_stdcell_liberty() {
  local root="$1" pdk="$2" f
  # Direct layout, e.g. $PDK_ROOT/$PDK/libs.ref/...
  f=$(ls "$root/$pdk"/libs.ref/*_stdcell/lib/*_typ_*.lib 2>/dev/null | head -n1 || true)
  [ -n "$f" ] && { printf '%s\n' "$f"; return 0; }
  # Ciel versioned layout, e.g. $PDK_ROOT/ciel/ihp-sg13/versions/<hash>/$PDK/...
  f=$(ls "$root"/ciel/*/versions/*/"$pdk"/libs.ref/*_stdcell/lib/*_typ_*.lib 2>/dev/null | head -n1 || true)
  [ -n "$f" ] && { printf '%s\n' "$f"; return 0; }
  f=$(ls "$root"/ciel/*/*/versions/*/"$pdk"/libs.ref/*_stdcell/lib/*_typ_*.lib 2>/dev/null | head -n1 || true)
  [ -n "$f" ] && { printf '%s\n' "$f"; return 0; }
  # One level deep, e.g. $PDK_ROOT/some-dir/$PDK/libs.ref/...
  f=$(ls "$root"/*/"$pdk"/libs.ref/*_stdcell/lib/*_typ_*.lib 2>/dev/null | head -n1 || true)
  [ -n "$f" ] && { printf '%s\n' "$f"; return 0; }
  # Last resort: bounded search.
  f=$(find "$root" -maxdepth 9 -type f -path "*/$pdk/libs.ref/*_stdcell/lib/*_typ_*.lib" 2>/dev/null | head -n1 || true)
  [ -n "$f" ] && { printf '%s\n' "$f"; return 0; }
  return 1
}

if [ -z "$STAT_JSON" ]; then
  if ! command -v yosys >/dev/null 2>&1; then
    # shellcheck disable=SC1091
    source tools/env-asic.sh >/dev/null 2>&1 || true
  fi
  if ! command -v yosys >/dev/null 2>&1; then
    echo "error: yosys not found; run 'source tools/env-asic.sh' first" >&2
    exit 1
  fi

  # Prefer the exact PDK root the last hardening run used, if available.
  RESOLVED_PDK_ROOT=""
  RESOLVED_PDK=""
  if [ -f runs/wokwi/resolved.json ]; then
    { read -r RESOLVED_PDK_ROOT; read -r RESOLVED_PDK; } < <(
      python3 -c "import json; d=json.load(open('runs/wokwi/resolved.json')); print(d.get('PDK_ROOT','')); print(d.get('PDK',''))"
    )
  fi

  LIB="${PDK_LIB:-}"
  if [ -z "$LIB" ]; then
    for root in "${RESOLVED_PDK_ROOT:-}" "$PDK_ROOT"; do
      [ -n "$root" ] || continue
      LIB="$(find_stdcell_liberty "$root" "${RESOLVED_PDK:-$PDK}" || true)"
      [ -n "$LIB" ] && break
    done
  fi
  if [ -z "$LIB" ] || [ ! -f "$LIB" ]; then
    echo "error: no stdcell liberty found." >&2
    echo "  searched : $PDK_ROOT  (PDK=$PDK)" >&2
    echo "  fix      : set PDK_ROOT to the PDK root, or PDK_LIB=/path/to/*_stdcell_typ_*.lib" >&2
    exit 1
  fi
  echo "liberty      : $LIB" >&2

  OUT_DIR="${TMPDIR:-/tmp/opencode}"
  mkdir -p "$OUT_DIR"
  STAT_JSON="$OUT_DIR/size-stat.json"
  YS="$OUT_DIR/size.ys"

  python3 - "$YS" "$STAT_JSON" "$LIB" <<'PY'
import sys, yaml
ys, js, lib = sys.argv[1:4]
info = yaml.safe_load(open("info.yaml"))["project"]
top = info["top_module"]
srcs = " ".join("src/" + s for s in info["source_files"])
with open(ys, "w") as f:
    f.write(f"read_verilog -sv {srcs}\n")
    f.write(f"hierarchy -top {top}\n")
    f.write(f"synth -top {top}\n")
    f.write(f"dfflibmap -liberty {lib}\n")
    f.write(f"abc -liberty {lib}\n")
    f.write(f"tee -o {js} stat -json -liberty {lib}\n")
PY

  echo "synthesizing (seconds, no P&R)..." >&2
  yosys -q -s "$YS"
fi

python3 - "$STAT_JSON" "$PDK" <<'PY'
import sys, json, yaml

stat_path, pdk = sys.argv[1:3]
stat = json.load(open(stat_path))
mods = stat["modules"]
top = yaml.safe_load(open("info.yaml"))["project"]["top_module"]
key = next((k for k in mods if k.lstrip("\\") == top), None)
if key is None:
    key = max(mods, key=lambda k: mods[k].get("num_cells", 0))
name, m = key, mods[key]

cells = m.get("num_cells", 0)
area = float(m.get("area") or 0.0)
seq = float(m.get("sequential_area") or 0.0)
by = m.get("num_cells_by_type", {})

info = yaml.safe_load(open("info.yaml"))["project"]
tiles = info.get("tiles", "8x4")
bbox = yaml.safe_load(open(f"tt/tech/{pdk}/tile_sizes.yaml"))[tiles]
x0, y0, x1, y1 = (float(v) for v in bbox.split())
die = (x1 - x0) * (y1 - y0)

print()
print(f"module       : {name.lstrip(chr(92))}")
print(f"cells        : {cells}")
print(f"area         : {area:,.1f} um^2")
if area:
    print(f"sequential   : {seq:,.1f} um^2 ({100 * seq / area:.1f}%)")
print(f"tile         : {tiles}  {x1 - x0:.2f} x {y1 - y0:.2f} um"
      f" = {die:,.0f} um^2 ({die / 1e6:.3f} mm^2)")
if area and die:
    u = 100 * area / die
    print(f"utilization  : {u:.2f}% of tile")
    for target in (50, 60):
        print(f"headroom     : ~{target / u:.0f}x to {target}%")
print()
print("top cells:")
for c, n in sorted(by.items(), key=lambda kv: -kv[1])[:8]:
    print(f"  {n:5d}  {c}")
print()
print("note: synthesis-only; final P&R area is typically 1.3-1.6x this.")
PY

# SRAM block lookup: count the configured macros, their shape and LEF size.
python3 - "$PDK" <<'PY'
import json
import os
import re
import sys
import yaml

pdk = sys.argv[1]
cfg_path = next(
    (p for p in ("src/config.json", "src/config_merged.json") if os.path.exists(p)),
    None,
)
if cfg_path is None:
    raise SystemExit(0)
macros = json.load(open(cfg_path)).get("MACROS") or {}
if not macros:
    raise SystemExit(0)

base = os.path.dirname(cfg_path)


def resolve(path):
    if path.startswith("dir::"):
        return os.path.normpath(os.path.join(base, path[len("dir::"):]))
    return path


def lef_size(paths):
    for path in paths or []:
        try:
            text = open(resolve(path), errors="ignore").read()
        except OSError:
            continue
        match = re.search(r"SIZE\s+([\d.]+)\s+BY\s+([\d.]+)\s*;", text)
        if match:
            return float(match.group(1)), float(match.group(2))
    return None, None


info = yaml.safe_load(open("info.yaml"))["project"]
tiles = info.get("tiles", "8x4")
bbox = yaml.safe_load(open(f"tt/tech/{pdk}/tile_sizes.yaml"))[tiles]
x0, y0, x1, y1 = (float(v) for v in bbox.split())
die = (x1 - x0) * (y1 - y0)

blocks = []
for cell, macro in macros.items():
    width, height = lef_size(macro.get("lef"))
    shape = re.search(r"_(\d+)x(\d+)_", cell)
    words = int(shape.group(1)) if shape else 0
    bits = int(shape.group(2)) if shape else 0
    ports = "2P" if "_2P_" in cell else "1P" if "_1P_" in cell else "?"
    for instance in (macro.get("instances") or {}):
        blocks.append((instance, cell, ports, words, bits, width, height))

if not blocks:
    raise SystemExit(0)

print()
print(f"SRAM blocks ({len(blocks)}):")
total_area = 0.0
total_words = 0
for instance, cell, ports, words, bits, width, height in blocks:
    area = (width or 0.0) * (height or 0.0)
    total_area += area
    total_words += words
    dims = f"{width:.2f} x {height:.2f} um" if width and height else "size unknown"
    shape = f"{words} x {bits}" if words and bits else "? x ?"
    print(
        f"  {instance:10s} {cell:38s} {ports}  {shape:10s}"
        f"  {dims:20s}  {area:10,.0f} um^2"
    )
print(
    f"  {'total':10s} {'':38s}     {total_words:5d} words"
    f"  {'':20s}  {total_area:10,.0f} um^2"
)
if die:
    print(
        f"  macro area   : {total_area:,.0f} um^2 "
        f"({100 * total_area / die:.2f}% of {tiles} tile)"
    )
print("  note: sizes from the macro LEF (SIZE); area excludes halo/power.")
PY
