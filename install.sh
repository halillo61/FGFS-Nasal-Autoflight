#!/usr/bin/env bash
set -euo pipefail

REPO_URL="https://github.com/halillo61/FGFS-Nasal-Autoflight"
FG_HOME="${FG_HOME:-$HOME/.fgfs}"
BACKUP_DIR="$FG_HOME/backup-nasal-autoflight-$(date +%Y%m%d-%H%M%S)"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd || true)"

uninstall() {
  echo "Uninstalling FGFS Nasal Autoflight Suite from $FG_HOME ..."
  rm -rf "$FG_HOME/Nasal_modules"
  for f in airport_hud.nas approach_hud.nas autoland.nas autoland_headless_harness.nas \
           autotaxi.nas flight_assist.nas msfs_mouse.nas msfs_settings.nas \
           tactical_radar.nas tactical_radar_kroki.nas yoke_hud.nas; do
    rm -f "$FG_HOME/Nasal/$f"
  done
  rm -f "$FG_HOME/msfs-mice.xml"
  echo "Done. Restart FlightGear to apply."
  exit 0
}

if [[ "${1:-}" == "--uninstall" || "${1:-}" == "-u" ]]; then
  uninstall
fi

SRC_DIR=""
TMP_DIR=""
cleanup() {
  if [[ -n "$TMP_DIR" && -d "$TMP_DIR" ]]; then
    rm -rf "$TMP_DIR"
  fi
}
trap cleanup EXIT

if [[ -n "$SCRIPT_DIR" && -d "$SCRIPT_DIR/Nasal" && -d "$SCRIPT_DIR/Nasal_modules" ]]; then
  SRC_DIR="$SCRIPT_DIR"
else
  echo "Downloading FGFS-Nasal-Autoflight from GitHub..."
  TMP_DIR="$(mktemp -d)"
  if command -v git >/dev/null 2>&1; then
    git clone --depth 1 "$REPO_URL.git" "$TMP_DIR/repo" >/dev/null 2>&1
    SRC_DIR="$TMP_DIR/repo"
  elif command -v curl >/dev/null 2>&1 && command -v tar >/dev/null 2>&1; then
    curl -sSL "$REPO_URL/archive/refs/heads/main.tar.gz" | tar -xz -C "$TMP_DIR"
    SRC_DIR="$TMP_DIR/FGFS-Nasal-Autoflight-main"
  else
    echo "Error: git or curl+tar is required." >&2
    exit 1
  fi
fi

mkdir -p "$FG_HOME/Nasal" "$FG_HOME/Nasal_modules"

if [[ -n "$(ls -A "$FG_HOME/Nasal" 2>/dev/null || true)" || -n "$(ls -A "$FG_HOME/Nasal_modules" 2>/dev/null || true)" || -f "$FG_HOME/msfs-mice.xml" ]]; then
  echo "Backing up existing Nasal/mouse files to: $BACKUP_DIR"
  mkdir -p "$BACKUP_DIR"
  [[ -d "$FG_HOME/Nasal" ]] && cp -a "$FG_HOME/Nasal" "$BACKUP_DIR/"
  [[ -d "$FG_HOME/Nasal_modules" ]] && cp -a "$FG_HOME/Nasal_modules" "$BACKUP_DIR/"
  [[ -f "$FG_HOME/msfs-mice.xml" ]] && cp -a "$FG_HOME/msfs-mice.xml" "$BACKUP_DIR/"
fi

echo "Installing Nasal loaders, Nasal_modules, and msfs-mice.xml into $FG_HOME ..."
cp -a "$SRC_DIR/Nasal/." "$FG_HOME/Nasal/"
cp -a "$SRC_DIR/Nasal_modules/." "$FG_HOME/Nasal_modules/"
[[ -f "$SRC_DIR/msfs-mice.xml" ]] && cp -a "$SRC_DIR/msfs-mice.xml" "$FG_HOME/msfs-mice.xml"

echo ""
echo "Installation complete!"
echo "  Target: $FG_HOME"
echo "  Mouse config: $FG_HOME/msfs-mice.xml (launch with --config=$FG_HOME/msfs-mice.xml)"
echo "  Restart FlightGear. Use Alt+J (Settings), Alt+L (Autoland), Alt+M (Radar/Autotaxi), Alt+P (All HUDs)."
