"""Offline macOS process benchmark for synthetic peripheral workloads."""
import argparse
import csv
import os
from pathlib import Path
from statistics import median
import subprocess
import sys
import tempfile
import time

BUILD = Path(__file__).resolve().parents[1] / ".build" / "peripheral"
BUILDS = ("baseline", "candidate")
SCENARIOS = {"idle": 5500, "prefs": 40_000, "version": 100_000,
             "layout": 300_000, "badge": 1000, "mixed": 25_000, "session": 12}


def sample_idle(pid, start_ns, duration_ms):
    duration_ns = duration_ms * 1_000_000
    delay = start_ns + duration_ns // 2 - time.perf_counter_ns()
    if delay > 0:
        time.sleep(delay / 1e9)
    # Only query this child. Darwin ps reports resident memory in KiB.
    output = subprocess.check_output(["/bin/ps", "-p", str(pid), "-o", "rss="],
                                     timeout=2).strip()
    elapsed = time.perf_counter_ns() - start_ns
    if not output.isdigit() or int(output) <= 0 or elapsed > duration_ns * 3 // 4:
        raise RuntimeError(f"invalid or late idle RSS sample at {elapsed / 1e6:.1f} ms")
    return int(output) * 1024, elapsed


def run_child(executable, args, idle_ms=None):
    exe = str(executable)
    with tempfile.TemporaryDirectory(dir=str(BUILD), prefix="bench-") as home, \
            tempfile.TemporaryFile(dir=home) as out:
        env = dict(PATH="/usr/bin:/bin", LC_ALL="C", HOME=home,
                   CFFIXED_USER_HOME=home, TMPDIR=home)
        actions = [(os.POSIX_SPAWN_DUP2, out.fileno(), 1)]
        idle_rss = sample_ns = None
        start = time.perf_counter_ns()
        pid = os.posix_spawn(exe, [exe, *args], env, file_actions=actions)
        try:
            if idle_ms is not None:
                idle_rss, sample_ns = sample_idle(pid, start, idle_ms)
        finally:
            _, status, usage = os.wait4(pid, 0)
        wall_ns = time.perf_counter_ns() - start
        code = os.waitstatus_to_exitcode(status)
        if code or usage.ru_maxrss <= 0:
            raise RuntimeError(f"{exe} {args} exit={code}, peak RSS={usage.ru_maxrss}")
        out.seek(0)
        digest = out.read().decode("utf-8").strip()
        if not digest:
            raise RuntimeError(f"{exe} {args} returned an empty digest")
        user = round(usage.ru_utime * 1e6)
        system = round(usage.ru_stime * 1e6)
        # Darwin wait4 reports the selected child's peak RSS in bytes.
        return dict(digest=digest,
                    user_us=user, system_us=system, cpu_us=user + system, wall_ns=wall_ns,
                    peak_rss_bytes=usage.ru_maxrss, idle_rss_bytes=idle_rss,
                    idle_sample_ns=sample_ns)


def measure(build, scenario, count):
    stats = run_child(BUILD / build, [scenario, str(count)], count if scenario == "idle" else None)
    return dict(scenario=scenario, count=count, build=build, **stats)


def public_row(row):
    return {k: v for k, v in row.items() if k not in ("digest", "idle_sample_ns")}


def collect(rounds):
    expected = {}
    for iteration in range(rounds + 1):
        for index, (scenario, count) in enumerate(SCENARIOS.items()):
            order = BUILDS if (iteration + index) % 2 else BUILDS[::-1]
            for position, build in enumerate(order, 1):
                row = measure(build, scenario, count)
                if row["digest"] != expected.setdefault(scenario, row["digest"]):
                    raise RuntimeError(f"digest mismatch: {scenario} {build} round {iteration}")
                yield dict(phase="warmup" if not iteration else "measured",
                           round=iteration, position=position, **row)


def summarize(rows):
    print("Digests match. Medians exclude warmup. Change = candidate / baseline - 1.")
    print("CPU = child user + system. Wall and peak RSS include startup through exit.")
    print("Idle RSS = one midpoint sample. Idle count is ms, others are iterations.")
    print("scenario metric          baseline   candidate     change")
    for scenario in SCENARIOS:
        samples = [r for r in rows if r["round"] and r["scenario"] == scenario]
        for field, label, scale in (("cpu_us", "CPU ms", 1000),
                                    ("wall_ns", "wall ms", 1e6),
                                    ("peak_rss_bytes", "peak RSS MiB", 1024**2),
                                    ("idle_rss_bytes", "idle RSS MiB", 1024**2)):
            if field == "idle_rss_bytes" and scenario != "idle":
                continue
            old, new = (median(r[field] for r in samples if r["build"] == b) / scale
                        for b in BUILDS)
            change = f"{new / old - 1:+.2%}" if old else "n/a"
            print(f"{scenario:8} {label:13} {old:10.3f} {new:11.3f} {change:>10}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rounds", type=int, default=8, help="measured pairs after one warmup pair")
    parser.add_argument("--csv", type=Path, help="create a new metrics CSV including warmup")
    args = parser.parse_args()
    if sys.platform != "darwin" or args.rounds < 1:
        parser.error("requires macOS and at least one measured round")
    for name in BUILDS:
        if not (BUILD / name).is_file() or not os.access(BUILD / name, os.X_OK):
            parser.error(f"missing executable {BUILD / name}")
    if args.csv and args.csv.exists():
        parser.error(f"refusing to overwrite {args.csv}")
    rows = list(collect(args.rounds))
    if args.csv:
        with args.csv.open("x", encoding="utf-8", newline="") as stream:
            writer = csv.DictWriter(stream, fieldnames=list(public_row(rows[0])), lineterminator="\n")
            writer.writeheader()
            writer.writerows(map(public_row, rows))
    summarize(rows)


if __name__ == "__main__":
    main()
