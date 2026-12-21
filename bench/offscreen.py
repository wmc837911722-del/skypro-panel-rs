"""Measure the same SwiftUI view with the reference and candidate components."""
import csv
from statistics import median
import subprocess

from measure import BUILD, BUILDS, run_child


def main():
    root = BUILD.parents[1]
    actors = {
        "baseline": BUILD / "reference-panel",
        "candidate": BUILD / "Skypro Panel.app/Contents/MacOS/Panel",
    }
    if not actors["candidate"].is_file():
        raise SystemExit("Run bash mac/build.sh first")
    subprocess.run(["swiftc", "-O", "-whole-module-optimization", "-Xlinker", "-dead_strip",
                    "-swift-version", "5", "-warnings-as-errors", "-parse-as-library",
                    root / "bench/Reference.swift", root / "mac/Preferences.swift",
                    "-o", actors["baseline"]], check=True)
    rows = []
    expected = None
    for k in range(9):
        for pos, name in enumerate(BUILDS if k % 2 else BUILDS[::-1], 1):
            stats = run_child(actors[name], ["--check-panel"])
            if expected is None:
                expected = stats["digest"]
            if stats["digest"] != expected:
                raise RuntimeError("offscreen layout dimensions differ")
            rows.append(dict(round=k, position=pos, build=name, cpu_us=stats["cpu_us"],
                             peak_rss_bytes=stats["peak_rss_bytes"], wall_ns=stats["wall_ns"]))
    with (BUILD / "offscreen.csv").open("w", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(rows[0]), lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)
    print(expected)
    for name in BUILDS:
        batch = [row for row in rows if row["round"] and row["build"] == name]
        print(name, "median CPU (ms)", median(r["cpu_us"] for r in batch) / 1000,
              "median peak RSS (MiB)", median(r["peak_rss_bytes"] for r in batch) / 2**20)


if __name__ == "__main__":
    main()
