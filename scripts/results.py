"""Builds results/README.md and the README table from results/raw (this version) and results/before."""

import json
import pathlib
import re

ROOT = pathlib.Path(__file__).parent.parent
OBJECTIVES = {
    1: ("API Pod deleted", "0 errors"),
    2: ("Node stopped", "recovered in < 5 min, 0 lost"),
    3: ("Primary database deleted", "failover in < 60 s, 0 lost"),
    4: ("+300 ms to the database", "no outage"),
    5: ("Network to the database cut for 30 s", "recovers alone, 0 lost"),
    6: (
        "Release that fails 20 % of requests",
        "rolled back alone in < 5 min",
    ),
    7: (
        "Whole database destroyed, restored from the backup",
        "back in < 30 min, same data",
    ),
    8: ("Schema change with two versions running", "0 errors"),
}


def load(folder):
    found = {}
    for path in sorted(folder.glob("*.json")) + sorted(folder.glob("*/res*.json")):
        text = path.read_text().strip()
        if not text:
            continue
        r = json.loads(text)
        for extra in ("capacity_restored_s", "rolled_back_s"):
            f = path.parent / extra
            if path.name == "result.json" and f.exists():
                r[extra] = int(f.read_text())
        found.setdefault(r["experiment"], []).append(r)
    return found


def cell(r):
    if r is None:
        return "not run"
    if r["experiment"] == 7:
        data = "same data" if r["same_data"] else "DATA DIFFERS"
        rows = r["after"].split("|")[0]
        return f"reads back in {r['reads_s']} s, writes in {r['writes_s']} s, {data} ({rows} rows)"
    parts = [f"{r['failed_requests']}/{r['requests_after_failure']} failed"]
    if r["last_error_s"] is not None:
        parts.append(f"last error at {r['last_error_s']} s")
    if "capacity_restored_s" in r:
        parts.append(f"capacity back in {r['capacity_restored_s']} s")
    if "rolled_back_s" in r:
        parts.append(f"rolled back in {r['rolled_back_s']} s")
    if r["experiment"] == 4:
        parts.append(
            f"read p95 {r['read_p95_ms_before']} → {r['read_p95_ms_after']} ms"
        )
    parts.append(f"{r['lost']} lost")
    return ", ".join(parts)


def table(data):
    rows = ["| Failure | Objective | Run 1 | Run 2 | Run 3 |", "|---|---|---|---|---|"]
    for n, (name, goal) in OBJECTIVES.items():
        if n in data:
            runs = {int(r["repetition"]): r for r in data[n]}
            rows.append(
                f"| {n}. {name} | {goal} | "
                + " | ".join(cell(runs.get(i)) for i in (1, 2, 3))
                + " |"
            )
    return "\n".join(rows)


now, before = load(ROOT / "results/raw"), load(ROOT / "results/before")
readme = ROOT / "README.md"
block = f"<!-- RESULTS -->\n{table(now)}\n<!-- /RESULTS -->"
text = readme.read_text()
text = re.sub(
    r"<!-- RESULTS -->(.*?<!-- /RESULTS -->)?", lambda _: block, text, flags=re.DOTALL
)
readme.write_text(text)
(ROOT / "results/tables.md").write_text(
    f"## Current version\n\n{table(now)}\n\n## Before the fixes\n\n{table(before)}\n"
)
