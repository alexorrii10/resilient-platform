"""Turns k6's raw samples into the numbers of the results table."""

import csv
import json
import pathlib
import re
import sys

out, n, rep, rate, title = pathlib.Path(sys.argv[1]), *sys.argv[2:6]
t0 = int((out / "injected_at").read_text())
failed: dict[int, list[int]] = {}
latency: list[tuple[int, str, float]] = []
with open(out / "samples.csv") as fh:
    for row in csv.DictReader(fh):
        second = int(row["timestamp"]) - t0
        op = re.search(r"op=(\w+)", row["extra_tags"] or "")
        if row["metric_name"] == "failed":
            failed.setdefault(second, []).append(int(float(row["metric_value"])))
        elif row["metric_name"] == "latency":
            latency.append((second, op and op[1], float(row["metric_value"])))


def p95(values):
    values = sorted(values)
    return round(values[int(len(values) * 0.95)]) if values else None


bad = [s for s, v in failed.items() if s >= 0 and any(v)]
after = [x for s, v in failed.items() if s >= 0 for x in v]
verify = dict(p.split("=") for p in (out / "verify.txt").read_text().split())
print(
    json.dumps(
        {
            "experiment": int(n),
            "repetition": int(rep),
            "title": title,
            "rate_per_second": int(rate),
            "requests_after_failure": len(after),
            "failed_requests": sum(after),
            "failed_before_injection": sum(
                x for s, v in failed.items() if s < 0 for x in v
            ),
            "first_error_s": min(bad, default=None),
            "last_error_s": max(bad, default=None),
            "read_p95_ms_before": p95(
                [v for s, op, v in latency if s < 0 and op == "read"]
            ),
            "read_p95_ms_after": p95(
                [v for s, op, v in latency if s >= 0 and op == "read"]
            ),
            **{k: int(v) for k, v in verify.items()},
        }
    )
)
