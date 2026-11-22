#!/usr/bin/env python3
# SPDX-License-Identifier: CERN-OHL-P-2.0
# Appends the summary of an OOC run (syn/ooc.tcl) to the results CSV, keyed by commit.
#
# usage: record.py <result.json> <results.csv>
#
# Nothing is recorded when tracked files have uncommitted changes, since the numbers would not
# belong to a commit. A row for the same commit, part and period is replaced.
import csv
import json
import subprocess
import sys

FIELDS = ["date", "commit", "subject", "part", "period_ns", "wns_ns", "fmax_mhz",
          "lut", "ff", "dsp", "bram", "vivado"]


def git(*args):
    return subprocess.run(["git", *args], check=True, capture_output=True, text=True).stdout.strip()


def main():
    result_path, csv_path = sys.argv[1], sys.argv[2]
    with open(result_path) as f:
        r = json.load(f)
    print(f"syn: Fmax {r['fmax_mhz']} MHz (WNS {r['wns_ns']} ns at {r['period_ns']} ns), "
          f"LUT {r['lut']}, FF {r['ff']}, DSP {r['dsp']}, BRAM {r['bram']}")
    print(f"syn: critical path {r['critical_from']} -> {r['critical_to']}")

    if git("status", "--porcelain", "--untracked-files=no"):
        print("syn: tracked files have uncommitted changes; not recording to", csv_path)
        return
    row = {
        "date": git("show", "-s", "--format=%cI", "HEAD"),
        "commit": git("rev-parse", "--short=10", "HEAD"),
        "subject": git("show", "-s", "--format=%s", "HEAD"),
        "part": r["part"],
        "period_ns": r["period_ns"],
        "wns_ns": r["wns_ns"],
        "fmax_mhz": r["fmax_mhz"],
        "lut": r["lut"],
        "ff": r["ff"],
        "dsp": r["dsp"],
        "bram": r["bram"],
        "vivado": r["vivado"],
    }
    rows = []
    try:
        with open(csv_path, newline="") as f:
            rows = list(csv.DictReader(f))
    except FileNotFoundError:
        pass
    key = (row["commit"], row["part"], str(row["period_ns"]))
    rows = [x for x in rows if (x["commit"], x["part"], x["period_ns"]) != key]
    rows.append(row)
    rows.sort(key=lambda x: x["date"])
    with open(csv_path, "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=FIELDS)
        w.writeheader()
        w.writerows(rows)
    print(f"syn: recorded {row['commit']} in {csv_path}")


if __name__ == "__main__":
    main()
