#!/bin/sh
# Regenerate small decoder fixtures from the repository photo and test patterns.
# Requires Python 3, ffmpeg and libjpeg-turbo's cjpeg only when regenerating.
set -eu
cd "$(dirname "$0")"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
ffmpeg -v error -i ../../example/assets/hd_baseline.jpg -vf scale=768:432 "$temp/src.ppm"
jpeg() {
  name=$1
  shift
  cjpeg -quality 85 "$@" -outfile "$name.jpg" "$temp/src.ppm"
}
jpeg base_420 -sample 2x2
jpeg base_422 -sample 2x1
jpeg base_444 -sample 1x1
jpeg base_gray -grayscale
jpeg prog_420 -progressive
jpeg restart_420 -restart 4
ffmpeg -v error -y -i "$temp/src.ppm" -vf scale=333:217 odd_333x217.jpg
ffmpeg -v error -f lavfi -i "nullsrc=s=2048x1536,format=rgb24,geq=r='if(lt(Y,H/2),34,39)':g='if(lt(Y,H/2),34,39)':b='if(lt(Y,H/2),34,39)'" -frames:v 1 "$temp/gray.ppm"
cjpeg -quality 85 -sample 1x1 -outfile sample_two_grays.jpg "$temp/gray.ppm"
pattern() {
  ffmpeg -v error -y -f lavfi -i testsrc=size=96x64:duration=0.04 -frames:v 1 "$@"
}
pattern -pix_fmt rgb24 rgb8.png
pattern -pix_fmt rgba rgba8.png
pattern -pix_fmt gray gray8.png
pattern -pix_fmt rgb48be rgb16.png
pattern -vf 'split[a][b];[a]palettegen[p];[b][p]paletteuse' indexed.png
pattern sample.gif
pattern -pix_fmt bgr24 sample_24.bmp
pattern -pix_fmt bgra sample_32.bmp

# A fixed stride-2 sampler sees only red in this repeated four-color tile.
python3 - <<'PYTHON'
import struct
import zlib

def chunk(kind, data):
    return (struct.pack(">I", len(data)) + kind + data
            + struct.pack(">I", zlib.crc32(kind + data)))

colors = bytes.fromhex("ff0000ff 00ff00ff 0000ffff ffff00ff")
rows = b"".join(b"\0" + colors[i:i + 8] * 512 for i in (0, 8))
header = struct.pack(">IIBBBBB", 1024, 512, 8, 6, 0, 0, 0)
with open("grid_rgba.png", "wb") as f:
    f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header)
            + chunk(b"IDAT", zlib.compress(rows * 256, 9)) + chunk(b"IEND", b""))
PYTHON
