## Current version

| Failure | Objective | Run 1 | Run 2 | Run 3 |
|---|---|---|---|---|
| 1. API Pod deleted | 0 errors | 0/406 failed, 0 lost | 0/404 failed, 0 lost | 0/398 failed, 0 lost |
| 2. Node stopped | recovered in < 5 min, 0 lost | 197/1452 failed, last error at 107 s, capacity back in 98 s, 0 lost | 28/1496 failed, last error at 150 s, capacity back in 93 s, 0 lost | 7/1499 failed, last error at 64 s, capacity back in 92 s, 0 lost |
| 3. Primary database deleted | failover in < 60 s, 0 lost | 73/900 failed, last error at 45 s, 0 lost | 61/903 failed, last error at 40 s, 0 lost | 61/902 failed, last error at 43 s, 0 lost |
| 4. +300 ms to the database | no outage | 0/499 failed, read p95 87 → 2425 ms, 0 lost | 0/513 failed, read p95 57 → 2325 ms, 0 lost | 0/519 failed, read p95 67 → 2321 ms, 0 lost |
| 5. Network to the database cut for 30 s | recovers alone, 0 lost | 281/481 failed, last error at 37 s, 0 lost | 303/496 failed, last error at 37 s, 0 lost | 300/487 failed, last error at 35 s, 0 lost |
| 6. Release that fails 20 % of requests | rolled back alone in < 5 min | 30/1508 failed, last error at 127 s, rolled back in 113 s, 0 lost | 26/1509 failed, last error at 114 s, rolled back in 115 s, 0 lost | 36/1494 failed, last error at 112 s, rolled back in 113 s, 0 lost |
| 7. Whole database destroyed, restored from the backup | back in < 30 min, same data | reads back in 78 s, writes in 87 s, same data (368 rows) | reads back in 79 s, writes in 87 s, same data (388 rows) | reads back in 77 s, writes in 85 s, same data (408 rows) |
| 8. Schema change with two versions running | 0 errors | 0/302 failed, 0 lost | 0/306 failed, 0 lost | 0/300 failed, 0 lost |

## Before the fixes

| Failure | Objective | Run 1 | Run 2 | Run 3 |
|---|---|---|---|---|
| 1. API Pod deleted | 0 errors | 0/412 failed, 0 lost | 0/410 failed, 0 lost | 0/409 failed, 0 lost |
| 3. Primary database deleted | failover in < 60 s, 0 lost | 592/728 failed, last error at 80 s, 0 lost | 373/743 failed, last error at 72 s, 0 lost | 413/885 failed, last error at 65 s, 0 lost |
| 8. Schema change with two versions running | 0 errors | 1/607 failed, last error at 0 s, 0 lost | not run | not run |
