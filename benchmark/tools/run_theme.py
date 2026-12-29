"""Run the release macOS theme comparison and retain every sample."""
import hashlib
import json
import math
import shutil
import statistics
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def measure():
    # Stage the benchmark away from synced folders and the regular example app.
    # This also keeps the extra 4K PNG out of normal example builds.
    with tempfile.TemporaryDirectory(prefix="fp_theme_") as tmp:
        stage = Path(tmp)
        for name in ("src", "lib", "hook", "pubspec.yaml", "example/assets",
                     "example/lib", "example/benchmark", "example/macos",
                     "example/pubspec.yaml"):
            source = ROOT / name
            if source.is_dir():
                shutil.copytree(source, stage / name, copy_function=shutil.copyfile,
                                ignore=shutil.ignore_patterns("ephemeral", "Pods", ".symlinks", "xcuserdata"))
            else:
                shutil.copyfile(source, stage / name)

        example = stage / "example"
        assets = example / "assets"
        subprocess.run(["ffmpeg", "-v", "error", "-i", assets / "photo_4k_baseline.jpg",
                        "-pix_fmt", "rgba", assets / "png_4k_rgba.png"], check=True)
        with (example / "pubspec.yaml").open("a") as f:
            f.write("\n    - assets/png_4k_rgba.png\n")
        subprocess.run(["flutter", "build", "macos", "--release",
                        "--dart-define=BENCH_LARGE_PNG=true", "--target", "benchmark/theme.dart"],
                       cwd=example, check=True)
        app = example / "build/macos/Build/Products/Release/fast_palette_example.app"
        result = subprocess.check_output([app / "Contents/MacOS/fast_palette_example"],
                                         cwd=example, timeout=300)
        report = json.loads(result)
        if len(report["cases"]) != 7:
            raise ValueError("Expected all seven workloads including the 4K PNG")
        report["cpu"] = subprocess.check_output(["sysctl", "-n", "machdep.cpu.brand_string"],
                                                text=True).strip()
        report["flutter"] = json.loads(subprocess.check_output(
            ["flutter", "--version", "--machine"]))["frameworkVersion"]
        for row in report["cases"]:
            row["sha256"] = hashlib.sha256((assets / row["asset"]).read_bytes()).hexdigest()
        return report


def main():
    report = measure()
    print("Per-image median (p95) in ms, then Flutter / theme16 median ratios")
    for row in report["cases"]:
        print(row["asset"], row["decoder"])
        medians = {}
        for name, times in row["samples_us"].items():
            if len(times) != report["runs"] or min(times) <= 0:
                raise ValueError(f"Missing or invalid samples for {name}")
            medians[name] = statistics.median(times) / 1000
            p95 = sorted(times)[math.ceil(0.95 * len(times)) - 1] / 1000
            print(f"  {name:17} {medians[name]:6.2f} ({p95:6.2f})")
        for name in ("flutter", "flutter112", "flutter112Cached"):
            print(f"  {name} / theme16 = {medians[name] / medians['theme16']:.2f}x")
    path = ROOT / "benchmark/results/theme.json"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(report, indent=2) + "\n")
    print(f"Raw timings saved to {path}")


if __name__ == "__main__":
    main()
