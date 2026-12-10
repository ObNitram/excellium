#!/usr/bin/env bash
# Installs, for the current user, the desktop entry of Excellium and its icon.
# Under Wayland the compositor finds the icon of a window only through the
# entry named after its application id: without it, the window has none, even
# under `flutter run`.
#
# The entry launches the executable given as argument, by default the release
# bundle that `flutter build linux --release` makes.
set -euo pipefail

app_folder="$(cd "$(dirname "$0")/.." && pwd)"
application_id="dev.excellium.excellium_app"
executable="$(realpath -m "${1:-$app_folder/build/linux/x64/release/bundle/excellium_app}")"
data_home="${XDG_DATA_HOME:-$HOME/.local/share}"
entry_folder="$data_home/applications"
icon_folder="$data_home/icons/hicolor/scalable/apps"

mkdir -p "$entry_folder" "$icon_folder"
sed "s|^Exec=.*|Exec=\"$executable\"|" \
  "$app_folder/linux/$application_id.desktop" \
  > "$entry_folder/$application_id.desktop"
# The icon of the other platforms fills its square: the margin brings it to the
# size of the icons around it in a panel.
sed 's|viewBox="0 0 1024 1024"|viewBox="-64 -64 1152 1152"|' \
  "$app_folder/assets/icon/app_icon.svg" \
  > "$icon_folder/$application_id.svg"

# KDE reads the entries from its cache; the other desktops, from the folder.
if command -v kbuildsycoca6 > /dev/null; then kbuildsycoca6 > /dev/null 2>&1; fi
if command -v update-desktop-database > /dev/null; then
  update-desktop-database "$entry_folder"
fi

echo "Entrée installée : $entry_folder/$application_id.desktop"
echo "Icône installée : $icon_folder/$application_id.svg"
if [[ ! -x "$executable" ]]; then
  echo "Le menu lancera $executable, qui n'existe pas encore :" \
    "flutter build linux --release le crée."
fi
