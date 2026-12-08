#!/bin/sh
# Render any addresses through RepriseRenderer (local simulation, no broadcast) and rasterize them.
#   reprise/tools/review.sh 0xabc… 0xdef…
# Writes reprise/previews/custom/<address>.svg and .png.
set -e
cd "$(dirname "$0")/../.."
[ $# -gt 0 ] || { echo "usage: $0 <address>..."; exit 2; }
list=$(printf '%s,' "$@"); list="[${list%,}]"
forge script script/ReprisePreviews.s.sol --sig "render(address[])" "$list" >/dev/null
for a in "$@"; do
  f="reprise/previews/custom/$(echo "$a" | tr 'A-F' 'a-f').svg"
  python3 -I -c "import sys; sys.path.insert(0,'reprise/handoff'); from make_study import render; render(open(sys.argv[1]).read(), 1200).save(sys.argv[1][:-4]+'.png')" "$f"
  echo "$f"
done
