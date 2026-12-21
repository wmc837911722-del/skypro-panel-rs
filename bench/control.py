"""Separate the effect of memoizing the language label from the Rust port."""
import csv
from pathlib import Path
from statistics import median
import subprocess

from measure import BUILD, SCENARIOS, measure, public_row


def block(code, first, after):
    start = code.index(first)
    return code[start:code.index(after, start)]


def build():
    old = (BUILD / "baseline.swift").read_text()
    new = (BUILD / "candidate.swift").read_text()
    language = ("@MainActor\nfinal class L10n", "// MARK: - Lightweight")
    detect = ("    static func detectSystemLanguage()", "    private static func resolve(")
    # Keep just the language cache and its invalidation. Use original Swift
    # detection, version handling, badge queries and positioning. No Rust linkage.
    cache = block(new, *language).replace(block(new, *detect), block(old, *detect))
    cache = cache.replace("#if RUST_PANEL", "#if CACHE_CONTROL")
    source = old.replace(block(old, *language), cache)
    swift = BUILD / "cache.swift"
    swift.write_text(source)
    exe = BUILD / "cache"
    subprocess.run(["swiftc", "-O", "-whole-module-optimization", "-Xlinker", "-dead_strip",
                    "-swift-version", "5", "-warnings-as-errors", "-parse-as-library",
                    "-D", "CACHE_CONTROL", swift, Path(__file__).with_name("work.swift"),
                    "-o", exe], check=True)
    check = subprocess.check_output([exe, "contracts", "1"])
    if check != (BUILD / "baseline.contracts").read_bytes():
        raise RuntimeError("cache-only output mismatch")


def main():
    build()
    modes = ("prefs", "version", "mixed")
    versions = ("baseline", "cache", "candidate")
    samples = []
    expected = {}
    # The three builds each occupy each position three times after warmup.
    for k in range(10):
        for scenario in modes:
            order = versions[k % 3:] + versions[:k % 3]
            for pos, version in enumerate(order, 1):
                row = measure(version, scenario, SCENARIOS[scenario])
                if expected.setdefault(scenario, row["digest"]) != row["digest"]:
                    raise RuntimeError(f"{scenario}: inconsistent results")
                samples.append(dict(round=k, position=pos, **row))
    with (BUILD / "control.csv").open("w", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=list(public_row(samples[0])), lineterminator="\n")
        writer.writeheader()
        writer.writerows(map(public_row, samples))
    print("Median CPU time (ms), Swift / Swift with cache / Rust with cache")
    for scenario in modes:
        print(scenario, [median(s["cpu_us"] for s in samples if s["round"] and
              s["scenario"] == scenario and s["build"] == version) / 1000 for version in versions])


if __name__ == "__main__":
    main()
