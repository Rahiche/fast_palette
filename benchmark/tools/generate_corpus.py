#!/usr/bin/env python3
"""Generate a reproducible, diverse 35+ image evaluation corpus in benchmark/corpus/.

Uses only Python stdlib + Homebrew cjpeg/jpegtran/ffmpeg/djpeg (zero external Python deps).
"""
import math
import os
import shutil
import struct
import subprocess
import zlib

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
OUT = os.path.join(ROOT, "benchmark", "corpus")
WEB_ASSETS = os.path.join(ROOT, "web_demo", "assets")
EX_ASSETS = os.path.join(ROOT, "example", "assets")


def run(cmd):
    subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def write_ppm(path, w, h, rgb_bytes):
    with open(path, "wb") as f:
        f.write(f"P6\n{w} {h}\n255\n".encode("ascii"))
        f.write(rgb_bytes)


def write_pgm(path, w, h, gray_bytes):
    with open(path, "wb") as f:
        f.write(f"P5\n{w} {h}\n255\n".encode("ascii"))
        f.write(gray_bytes)


def png_chunk(chunk_type, data):
    return (
        struct.pack(">I", len(data))
        + chunk_type
        + data
        + struct.pack(">I", zlib.crc32(chunk_type + data) & 0xFFFFFFFF)
    )


def write_png(path, w, h, color_type, bit_depth, raw_rows, plte=None, trns=None, interlace=0):
    ihdr = struct.pack(">IIBBBBB", w, h, bit_depth, color_type, 0, 0, interlace)
    idat = zlib.compress(raw_rows, level=6)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n")
        f.write(png_chunk(b"IHDR", ihdr))
        if plte is not None:
            f.write(png_chunk(b"PLTE", plte))
        if trns is not None:
            f.write(png_chunk(b"tRNS", trns))
        f.write(png_chunk(b"IDAT", idat))
        f.write(png_chunk(b"IEND", b""))


def write_adam7_rgb_png(path, w, h, rgb_bytes):
    # Adam7 pass specs: (x_start, y_start, x_step, y_step)
    passes = [
        (0, 0, 8, 8),
        (4, 0, 8, 8),
        (0, 4, 4, 8),
        (2, 0, 4, 4),
        (0, 2, 2, 4),
        (1, 0, 2, 2),
        (0, 1, 1, 2),
    ]
    raw = bytearray()
    for xs, ys, xstep, ystep in passes:
        if xs >= w or ys >= h:
            continue
        for y in range(ys, h, ystep):
            raw.append(0)
            row_off = y * w * 3
            for x in range(xs, w, xstep):
                o = row_off + x * 3
                raw.extend(rgb_bytes[o:o + 3])
    write_png(path, w, h, 2, 8, bytes(raw), interlace=1)


def jpg_to_ppm(src_jpg, dst_ppm, scale_w=None, scale_h=None):
    if scale_w and scale_h:
        run([
            "ffmpeg", "-y", "-i", src_jpg,
            "-vf", f"scale={scale_w}:{scale_h}:flags=lanczos",
            dst_ppm,
        ])
    else:
        run(["djpeg", "-outfile", dst_ppm, src_jpg])


def make_cjpeg(src_ppm, dst_jpg, quality=80, sample="2x2", progressive=False, restart=0, gray=False, opt=True):
    cmd = ["cjpeg", "-quality", str(quality)]
    if gray:
        cmd += ["-grayscale"]
    else:
        cmd += ["-sample", sample]
    if progressive:
        cmd += ["-progressive"]
    if restart > 0:
        cmd += ["-restart", str(restart)]
    if opt:
        cmd += ["-optimize"]
    cmd += ["-outfile", dst_jpg, src_ppm]
    run(cmd)


def main():
    os.makedirs(OUT, exist_ok=True)
    tmp_ppm = os.path.join(OUT, "_tmp.ppm")

    # 1. Copy canonical real assets
    copies = [
        (os.path.join(WEB_ASSETS, "tokyo.jpg"), "real_tokyo.jpg"),
        (os.path.join(WEB_ASSETS, "wave.jpg"), "real_wave.jpg"),
        (os.path.join(WEB_ASSETS, "aurora.jpg"), "real_aurora.jpg"),
        (os.path.join(WEB_ASSETS, "botanical.jpg"), "real_botanical.jpg"),
        (os.path.join(EX_ASSETS, "hd_baseline.jpg"), "real_hd_baseline.jpg"),
        (os.path.join(EX_ASSETS, "photo_4k_baseline.jpg"), "real_4k_baseline.jpg"),
        (os.path.join(EX_ASSETS, "photo_4k_progressive.jpg"), "real_4k_progressive.jpg"),
        (os.path.join(EX_ASSETS, "sample_rgba.png"), "real_sample_rgba.png"),
        (os.path.join(EX_ASSETS, "sample_indexed.png"), "real_sample_indexed.png"),
        (os.path.join(EX_ASSETS, "tiny_96x64.jpg"), "real_tiny_96x64.jpg"),
    ]
    for src, name in copies:
        shutil.copy2(src, os.path.join(OUT, name))

    # 2. Re-encoded 4K JPEG variants (Q50, Q75, Q90, 4:2:2, 4:4:4, Grayscale, DRI/RST, Progressive Q75/Q90)
    src_4k = os.path.join(EX_ASSETS, "photo_4k_baseline.jpg")
    jpg_to_ppm(src_4k, tmp_ppm)
    make_cjpeg(tmp_ppm, os.path.join(OUT, "k4_base_q50_420.jpg"), quality=50, sample="2x2")
    make_cjpeg(tmp_ppm, os.path.join(OUT, "k4_base_q75_420.jpg"), quality=75, sample="2x2")
    make_cjpeg(tmp_ppm, os.path.join(OUT, "k4_base_q90_420.jpg"), quality=90, sample="2x2")
    make_cjpeg(tmp_ppm, os.path.join(OUT, "k4_base_q95_420.jpg"), quality=95, sample="2x2")
    make_cjpeg(tmp_ppm, os.path.join(OUT, "k4_base_q85_422.jpg"), quality=85, sample="2x1")
    make_cjpeg(tmp_ppm, os.path.join(OUT, "k4_base_q85_444.jpg"), quality=85, sample="1x1")
    make_cjpeg(tmp_ppm, os.path.join(OUT, "k4_base_q85_gray.jpg"), quality=85, gray=True)
    make_cjpeg(tmp_ppm, os.path.join(OUT, "k4_base_q80_rst.jpg"), quality=80, sample="2x2", restart=16)
    make_cjpeg(tmp_ppm, os.path.join(OUT, "k4_prog_q75_420.jpg"), quality=75, sample="2x2", progressive=True)
    make_cjpeg(tmp_ppm, os.path.join(OUT, "k4_prog_q90_420.jpg"), quality=90, sample="2x2", progressive=True)
    make_cjpeg(tmp_ppm, os.path.join(OUT, "k4_prog_q85_444.jpg"), quality=85, sample="1x1", progressive=True)
    make_cjpeg(tmp_ppm, os.path.join(OUT, "k4_prog_q85_gray.jpg"), quality=85, gray=True, progressive=True)
    make_cjpeg(tmp_ppm, os.path.join(OUT, "k4_prog_q80_rst.jpg"), quality=80, sample="2x2", progressive=True, restart=16)

    # Also progressive variants of the 4 vivid editorial photos (for progressive byte-skip & DC-only audit!)
    for tag in ("tokyo", "wave", "aurora", "botanical"):
        src = os.path.join(WEB_ASSETS, f"{tag}.jpg")
        jpg_to_ppm(src, tmp_ppm)
        make_cjpeg(tmp_ppm, os.path.join(OUT, f"prog_{tag}_q85.jpg"), quality=85, sample="2x2", progressive=True)
        make_cjpeg(tmp_ppm, os.path.join(OUT, f"base_{tag}_q85_444.jpg"), quality=85, sample="1x1")
        make_cjpeg(tmp_ppm, os.path.join(OUT, f"base_{tag}_q75_422.jpg"), quality=75, sample="2x1")
        make_cjpeg(tmp_ppm, os.path.join(OUT, f"base_{tag}_q75_rst.jpg"), quality=75, sample="2x2", restart=8)
        make_cjpeg(tmp_ppm, os.path.join(OUT, f"base_{tag}_q85_gray.jpg"), quality=85, gray=True)

    # 3. 1080p & 4K PNGs from real photo + 16-bit + Adam7 interlaced + Gray8 + RGBA alpha
    run(["ffmpeg", "-y", "-i", src_4k, "-vf", "scale=1920:1080:flags=lanczos", "-pix_fmt", "rgba", os.path.join(OUT, "png_1080p_rgba.png")])
    run(["ffmpeg", "-y", "-i", src_4k, "-pix_fmt", "rgba", os.path.join(OUT, "png_4k_rgba.png")])
    run(["ffmpeg", "-y", "-i", os.path.join(WEB_ASSETS, "tokyo.jpg"), "-pix_fmt", "rgb24", os.path.join(OUT, "png_tokyo_rgb8.png")])
    run(["ffmpeg", "-y", "-i", os.path.join(WEB_ASSETS, "wave.jpg"), "-pix_fmt", "gray", os.path.join(OUT, "png_wave_gray8.png")])
    run(["ffmpeg", "-y", "-i", os.path.join(WEB_ASSETS, "aurora.jpg"), "-pix_fmt", "rgb48be", os.path.join(OUT, "png_aurora_rgb16.png")])
    jpg_to_ppm(os.path.join(WEB_ASSETS, "botanical.jpg"), tmp_ppm, scale_w=640, scale_h=360)
    with open(tmp_ppm, "rb") as f:
        header = f.readline()
        while True:
            line = f.readline()
            if not line.startswith(b"#"):
                break
        dims = line.split()
        _maxval = f.readline()
        ppm_rgb = f.read()
    write_adam7_rgb_png(os.path.join(OUT, "png_adam7_rgb8.png"), int(dims[0]), int(dims[1]), ppm_rgb)

    # 4. Small-resolution JPEG (triggers full IDCT < 256px)
    jpg_to_ppm(os.path.join(WEB_ASSETS, "tokyo.jpg"), tmp_ppm, scale_w=128, scale_h=128)
    make_cjpeg(tmp_ppm, os.path.join(OUT, "small_tokyo_128.jpg"), quality=85, sample="2x2")

    # 5. Synthetic stress & perceptual edge-case images (saved as PNG + JPEG where applicable)
    w, h = 512, 512

    # 5a. 256-level smooth grayscale ramp
    buf = bytearray(w * h * 3)
    for y in range(h):
        for x in range(w):
            v = x >> 1
            o = (y * w + x) * 3
            buf[o] = buf[o + 1] = buf[o + 2] = v
    write_ppm(tmp_ppm, w, h, buf)
    make_cjpeg(tmp_ppm, os.path.join(OUT, "syn_gray_ramp.jpg"), quality=95, gray=True)
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        for x in range(w):
            v = x >> 1
            raw.extend((v, v, v))
    write_png(os.path.join(OUT, "syn_gray_ramp.png"), w, h, 2, 8, bytes(raw))

    # 5b. Low-contrast dark gradient (RGB 10..42)
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        for x in range(w):
            raw.extend((10 + (x >> 4), 10 + (y >> 4), 14 + ((x + y) >> 5)))
    write_png(os.path.join(OUT, "syn_dark_grad.png"), w, h, 2, 8, bytes(raw))

    # 5c. High-key pastel gradient
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        for x in range(w):
            r = 215 + ((x * 40) // w)
            g = 210 + ((y * 42) // h)
            b = 220 + (((w - x) * 34) // w)
            raw.extend((r, g, b))
    write_png(os.path.join(OUT, "syn_pastel_grad.png"), w, h, 2, 8, bytes(raw))

    # 5d. Flat UI icon (6 exact colors + transparent background)
    palette_colors = [
        (230, 57, 70, 255),
        (241, 250, 238, 255),
        (168, 218, 220, 255),
        (69, 123, 157, 255),
        (29, 53, 87, 255),
        (255, 183, 3, 255),
    ]
    raw = bytearray()
    for y in range(256):
        raw.append(0)
        for x in range(256):
            dx, dy = x - 128, y - 128
            if dx * dx + dy * dy > 110 * 110:
                raw.extend((0, 0, 0, 0))
            else:
                ci = ((x // 48) + (y // 64)) % len(palette_colors)
                raw.extend(palette_colors[ci])
    write_png(os.path.join(OUT, "syn_ui_icon.png"), 256, 256, 6, 8, bytes(raw))

    # 5e. Small neon accent test (1.5% vivid magenta + 1% vivid cyan accent dots on dark navy)
    # Tests whether 8x8 DC averaging or 4-bit binning weakens tiny 2-6px high-saturation accents!
    accent_ppm = bytearray(w * h * 3)
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        for x in range(w):
            # Subtle dark navy background variation
            r = 12 + (y >> 6)
            g = 16 + (x >> 6)
            b = 34 + ((x + y) >> 6)
            # Scattered 3x3 and 16x16 vivid magenta accents (~1.5% area)
            if (100 <= x < 164 and 100 <= y < 164):
                r, g, b = 255, 20, 147  # vivid neon pink
            elif ((x % 64) < 3 and (y % 64) < 3):
                r, g, b = 0, 245, 255   # tiny 3x3 neon cyan dots (attenuated by 8x8 DC!)
            o = (y * w + x) * 3
            accent_ppm[o] = r
            accent_ppm[o + 1] = g
            accent_ppm[o + 2] = b
            raw.extend((r, g, b))
    write_ppm(tmp_ppm, w, h, accent_ppm)
    make_cjpeg(tmp_ppm, os.path.join(OUT, "syn_neon_accent.jpg"), quality=90, sample="1x1")
    make_cjpeg(tmp_ppm, os.path.join(OUT, "syn_neon_accent_420.jpg"), quality=80, sample="2x2")
    write_png(os.path.join(OUT, "syn_neon_accent.png"), w, h, 2, 8, bytes(raw))

    # 5f. Worst-case uniform RGB noise (512x512)
    seed = 0x12345678
    raw = bytearray()
    for y in range(w):
        raw.append(0)
        for x in range(w):
            seed = (seed * 1664525 + 1013904223) & 0xFFFFFFFF
            raw.extend(((seed >> 16) & 0xFF, (seed >> 8) & 0xFF, seed & 0xFF))
    write_png(os.path.join(OUT, "syn_rgb_noise.png"), w, h, 2, 8, bytes(raw))

    # 6. Extra formats: GIF (LZW indexed), BMP (24/32-bit), and WebP (1080p/4K)
    run(["ffmpeg", "-y", "-i", os.path.join(WEB_ASSETS, "tokyo.jpg"), "-vf", "scale=640:360,split[s0][s1];[s0]palettegen=max_colors=128[p];[s1][p]paletteuse", os.path.join(OUT, "extra_tokyo.gif")])
    run(["ffmpeg", "-y", "-i", os.path.join(WEB_ASSETS, "wave.jpg"), "-vf", "scale=640:360", "-pix_fmt", "bgr24", os.path.join(OUT, "extra_wave_24.bmp")])
    run(["ffmpeg", "-y", "-i", os.path.join(WEB_ASSETS, "aurora.jpg"), "-vf", "scale=640:360", "-pix_fmt", "bgra", os.path.join(OUT, "extra_aurora_32.bmp")])
    run(["ffmpeg", "-y", "-i", src_4k, "-vf", "scale=1920:1080", "-quality", "82", os.path.join(OUT, "extra_1080p.webp")])
    run(["ffmpeg", "-y", "-i", src_4k, "-quality", "82", os.path.join(OUT, "extra_4k.webp")])

    if os.path.exists(tmp_ppm):
        os.remove(tmp_ppm)

    files = sorted(os.listdir(OUT))
    print(f"Generated {len(files)} corpus files in {OUT}:")
    total = 0
    for name in files:
        sz = os.path.getsize(os.path.join(OUT, name))
        total += sz
        print(f"  {name:32s} {sz/1024:8.1f} KB")
    print(f"Total corpus size: {total / (1024 * 1024):.1f} MB")


if __name__ == "__main__":
    main()
