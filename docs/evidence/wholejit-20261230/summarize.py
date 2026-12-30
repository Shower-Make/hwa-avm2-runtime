from collections import defaultdict
from pathlib import Path
from statistics import median
import csv
import math

ROOT = Path(__file__).resolve().parent


def csv_rows(name):
    with (ROOT / name).open(encoding="utf-8-sig", newline="") as file:
        return list(csv.DictReader(file))


def need(condition, message):
    if not condition:
        raise ValueError(message)


def collect():
    signatures = {}
    runtime = {}
    modes = {"tape", "typed", "jit"}
    for group in ("base-pair", "new-pair", "runtime"):
        for trial in range(1, 4):
            name = f"{group}{trial}.csv"
            samples = defaultdict(dict)
            for row in csv_rows(name):
                case = row["name"]
                sig = tuple(int(row[k]) for k in ("n", "checksum", "instructions"))
                need(signatures.setdefault(case, sig) == sig, f"Output differs for {case} in {name}")
                t = float(row["ms"])
                series = samples[case, row["mode"]]
                index = int(row["sample"])
                need(index not in series and math.isfinite(t) and t >= 0, f"Invalid sample in {name}")
                series[index] = t
            need(len(signatures) == 6 and set(samples) == {(c, m) for c in signatures for m in modes},
                 f"Missing workload or mode in {name}")
            for key, series in samples.items():
                need(set(series) == set(range(8)), f"Missing sample in {name} for {key}")
                runtime.setdefault((group, *key), []).append(median(series[i] for i in range(1, 8)))

    flash = defaultdict(list)
    for player, version in ((23, "23,0,0,207"), (35, "35.0.0.204")):
        for trial in range(1, 4):
            name = f"flash{player}-run{trial}.txt"
            lines = (ROOT / name).read_text(encoding="utf-8-sig").splitlines()
            need(lines[:2] == [f"HWA_COMPARE_V1|WIN {version}|StandAlone|debug=false", "frames|0|1|0|1"]
                 and lines[-1] == "END_HWA_COMPARE", f"Unexpected Flash capture in {name}")
            seen = set()
            for line in lines[2:-1]:
                case, n, checksum, repeats, times = line.split("|")
                values = [int(t) for t in times.split(",")]
                need(case not in seen and (int(n), int(checksum)) == signatures[case][:2]
                     and int(repeats) > 0 and len(values) == 7 and min(values) > 0,
                     f"Invalid Flash samples in {name} for {case}")
                seen.add(case)
                flash[player, case].append(median(values) / int(repeats))
            need(seen == set(signatures), f"Missing Flash workload in {name}")

    for name in ("base-flash-stats.csv", "new-flash-stats.csv", "runtime-stats.csv",
                 "legacy-abi-stats.csv", "hlc-probe-stats.csv"):
        seen = set()
        for row in csv_rows(name):
            key = (row["name"], row["mode"])
            need(key not in seen and tuple(int(row[k]) for k in ("n", "checksum", "instructions"))
                 == signatures[key[0]], f"Invalid stats record in {name} for {key}")
            seen.add(key)
        need(seen == {(c, m) for c in signatures for m in modes}, f"Missing stats rows in {name}")

    yield ["workload", "n", "checksum", "instructions", "flash23_ms", "flash35_ms", "base_jit_ms",
           "new_jit_ms", "new_typed_ms", "new_tape_ms", "new_vs_base_pct", "flash23_over_new", "flash35_over_new"]
    for case, sig in signatures.items():
        f23, f35 = [median(flash[player, case]) for player in (23, 35)]
        old, new = [median(runtime[group, case, "jit"]) for group in ("base-pair", "new-pair")]
        typed, tape = [median(runtime["new-pair", case, m]) for m in ("typed", "tape")]
        yield [case, *sig, *(f"{x:.6f}" for x in (f23, f35, old, new, typed, tape,
                                                  (new / old - 1) * 100, f23 / new, f35 / new))]


if __name__ == "__main__":
    import sys
    csv.writer(sys.stdout, lineterminator="\n").writerows(collect())
