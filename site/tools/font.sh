#!/bin/sh
# Cuts the app's OpenMono down to the letters the site has a use for, as web/OpenMono.woff2. Run it when the
# site needs others. It takes hb-subset and brotli, both from Homebrew.
set -eu
cd "$(dirname "$0")/.."
cut=$(mktemp -t openmono)
trap 'rm -f "$cut"' EXIT
hb-subset ../rolling-blood/app/fonts/OpenMono-Regular.ttf --unicodes=20-7E,A0-FF,2013,2014,2018,2019,201C,201D,2026 --layout-features= --no-hinting -o "$cut"
python3 - "$cut" web/OpenMono.woff2 <<'PY'
import struct, subprocess, sys
# A woff2 is the font's tables one after another, squeezed by brotli, with a list of them before.
KNOWN = 'cmap head hhea hmtx maxp name OS/2 post cvt  fpgm glyf loca prep CFF  VORG EBDT EBLC gasp hdmx kern LTSH PCLT VDMX vhea vmtx BASE GDEF GPOS GSUB'
KNOWN = [KNOWN[i:i + 4] for i in range(0, len(KNOWN), 5)]
font = open(sys.argv[1], 'rb').read()
def base128(n):
    out = [n & 127]
    while n := n >> 7: out.append(n & 127 | 128)
    return bytes(reversed(out))
tables = []
for i in range(struct.unpack('>H', font[4:6])[0]):
    tag, _, at, long = struct.unpack('>4sIII', font[12 + i * 16:28 + i * 16])
    tables.append((tag.decode(), font[at:at + long]))
listed = b''
for tag, data in tables:
    # glyf and loca are as they were, which is said by a 3.
    kind = 3 << 6 if tag in ('glyf', 'loca') else 0
    listed += bytes([kind | KNOWN.index(tag)]) + base128(len(data)) if tag in KNOWN else bytes([kind | 63]) + tag.encode() + base128(len(data))
squeezed = subprocess.run(['brotli', '-q', '11', '-c'], input=b''.join(d for _, d in tables), capture_output=True, check=True).stdout
whole = 12 + 16 * len(tables) + sum(len(d) + 3 & ~3 for _, d in tables)
body = listed + squeezed
body += bytes(-(48 + len(body)) % 4)
head = struct.pack('>4s4sIHHIIHHIIIII', b'wOF2', font[:4], 48 + len(body), len(tables), 0, whole, len(squeezed), 1, 0, 0, 0, 0, 0, 0)
open(sys.argv[2], 'wb').write(head + body)
PY
ls -l web/OpenMono.woff2 | awk '{print $5, $9}'
