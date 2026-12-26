# How the results are measured

One experiment is `tests/chaos/run.sh <number> <repetition>`:

1. k6 sends 10 requests per second (80 % reads, 15 % reservations, 5 % cancellations) at a **constant arrival rate**: if the API slows down, it still receives the same number of requests.
2. After 20 s, the script causes the failure and writes down the time.
3. k6 saves every id the API confirmed with a `201`. At the end, `verify.sh` compares them with the rows in PostgreSQL.

| Field | Meaning |
|---|---|
| `failed` | 5xx answers and network errors after the failure. A `409` (slot taken) is a correct answer |
| `last error at` | Seconds between the failure and the last failed request |
| `lost` | Confirmed to the client but not in the table. Must be 0 |
| `unconfirmed` | In the table, but the client never received the answer. Possible; the idempotency key makes repeating safe |

The raw samples are not in Git because of their size. `scripts/results.py` builds [tables.md](tables.md) from them. The JSON files of the version before the fixes are in [before](before).
