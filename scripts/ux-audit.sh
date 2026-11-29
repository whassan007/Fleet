#!/bin/bash
# Captures Fleet's Wired interface at the UX acceptance window sizes and writes measured evidence.
#
# Usage: scripts/ux-audit.sh <path/to/Fleet.app> <label> [project-path] [screens...]
#   label:   output folder under reports/ux-audit/screenshots/<label>/  (e.g. before, after)
#   screens: sidebar destinations (default: flow overview quality git activity)
#
# Each capture launches a separate instance (`open -n`) that renders its own window to PNG in-process
# (see Sources/Fleet/Workspace/LayoutSnapshotHarness.swift), writes a .json measurement sidecar and quits.
# Requires the Wired interface (`defaults read dev.fleet.Fleet fleet.interfaceMode` == wired).
set -euo pipefail
cd "$(dirname "$0")/.."
APP=${1:?app path}; LABEL=${2:?label}; PROJECT=${3:-$PWD}; shift 3 || true
SCREENS=("$@"); [ ${#SCREENS[@]} -eq 0 ] && SCREENS=(flow overview quality git activity)
OUT="$PWD/reports/ux-audit/screenshots/$LABEL"
mkdir -p "$OUT"
SIZES=(1024x700 1280x800 1440x900 1512x982 1920x1080 2560x1440 3440x1440)

for screen in "${SCREENS[@]}"; do
  for size in "${SIZES[@]}"; do
    png="$OUT/$screen-$size.png"
    rm -f "$png" "${png%.png}.json"
    open -n "$APP" --args --project="$PROJECT" --window-size="$size" --select="$screen" \
      --snapshot="$png" --snapshot-delay=7 --quit-after-snapshot
    for _ in $(seq 1 60); do [ -f "${png%.png}.json" ] && break; sleep 1; done
    if [ -f "$png" ]; then echo "captured $screen $size"; else echo "FAILED  $screen $size"; fi
    sleep 1
  done
done
