#!/usr/bin/env bash
# Renders, from assets/icon/app_icon.svg, the images that
# `dart run flutter_launcher_icons` turns into the icons of each platform.
# Needs Google Chrome (or CHROME=<another Chromium>).
set -euo pipefail

icon_folder="$(cd "$(dirname "$0")/../assets/icon" && pwd)"
chrome="${CHROME:-google-chrome}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

render() {
  "$chrome" --headless=new --disable-gpu --hide-scrollbars \
    --allow-file-access-from-files --default-background-color=00000000 \
    --window-size=1024,1024 --screenshot="$2" "file://$1" 2>/dev/null
}

# Web and Windows: the icon fills the whole image.
render "$icon_folder/app_icon.svg" "$icon_folder/app_icon.png"

# macOS: Apple's grid leaves a 100 px margin around an 824 px icon, for its
# shadow.
cat > "$work/app_icon_macos.svg" <<SVG
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">
  <filter id="shadow" x="-10%" y="-10%" width="120%" height="125%">
    <feDropShadow dx="0" dy="12" stdDeviation="12" flood-color="#000" flood-opacity="0.3"/>
  </filter>
  <image href="file://$icon_folder/app_icon.svg" x="100" y="100" width="824" height="824" filter="url(#shadow)"/>
</svg>
SVG
render "$work/app_icon_macos.svg" "$icon_folder/app_icon_macos.png"
