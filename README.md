# Resilient platform

A small reservations API and, above all, the platform around it: it survives losing a Pod, a node or the primary database, and rolls back a bad release by itself. Every claim below comes with the script that measures it.

It is the first of three connected projects. The second one, [secure-platform](https://github.com/alexorrii10/secure-platform), attacks and hardens this platform. The third one, [realtime-data-pipeline](https://github.com/alexorrii10/realtime-data-pipeline), turns changes like these into analytics.

[![Demo video](docs/img/demo.png)](docs/demo.mp4)

*Video (51 s, in Spanish), with clients booking all the time: a faulty release withdraws itself, then the primary database is deleted. No confirmed booking is lost. Of 3,405 requests, 237 failed: 198 with 503 while the database changed over, 30 with 500 from the faulty release, 7 when the laptop froze for a few seconds before the release, and 2 booking conflicts. Long waits are shortened; the clock in the corner is the real one. The last sentence was reworded after recording, because it blamed all 237 on the first two causes.*

```mermaid
flowchart LR
  client([Client]) --> envoy[Envoy Gateway]
  envoy -->|95 %| stable[API stable ×3]
  envoy -->|5 % → 50 %| canary[API canary]
  stable & canary --> primary[(PostgreSQL primary)]
  stable -.->|reads during a failover| replicas[(2 replicas)]
  primary ==>|synchronous| replicas
  primary -->|WAL + daily backup| s3[(Object storage)]
  primary --> notifier[Outbox notifier]
  git[(Git)] --> argo[Argo CD] --> cluster[Everything in the cluster]
  prom[Prometheus] -->|error rate and p95 of the canary| rollouts[Argo Rollouts]
  rollouts -->|promote or roll back| envoy
```

## Results

Measured on a **2017 laptop with 2 cores**, with three Kubernetes nodes inside one virtual machine, at 10 requests per second. Latency describes the laptop; the number of errors, lost reservations and recovery times describe the design. All three repetitions are published, not the best one.

<!-- RESULTS -->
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
<!-- /RESULTS -->

**A total disaster can lose up to about 5 minutes of reservations.** The three runs of experiment 7 archive the last change just before the destruction. Without that help, the 20 reservations written seconds earlier were [lost](results/loss/restore-without-last-wal.json): PostgreSQL archives a segment when it fills up or every 5 minutes. "0 lost" holds while one instance survives, not when all of them and their disks disappear. The restored database had only a few hundred rows; a real one takes longer.

**Limit of the laptop**, with k6 running on it too, 45 s per step:

| Requests per second | Failed | Median | p95 |
|---|---|---|---|
| 20 | 0 of 880 | 15 ms | 49 ms |
| 40 | 0 of 1785 | 14 ms | 121 ms |
| 60 | 0 of 2620 | 20 ms | **988 ms** |
| 80 | 0 of 3514 | 42 ms | **910 ms** |
| 100 | 0 of 4359 | 80 ms | **1060 ms** |

The 300 ms objective breaks between 40 and 60. Nothing fails after that, it gets slow, and the autoscaler goes from 3 to 6 Pods. One run per step.

The method, the raw definition of each metric and the earlier (worse) measurements are in [results](results/README.md). The best stories are [why the API took longer to recover than PostgreSQL](docs/informes/2026-12-26-relevo-de-la-primaria.md) and [the restore that ended healthy and empty](docs/informes/2026-12-27-restauracion-vacia.md) (in Spanish).

## Try it

You need Docker with 6 GB for `lite` (12 GB for the full profile), and Git. Everything else is downloaded into `.tools/`, with versions pinned and checksums verified. Your `~/.kube` is not touched.

```bash
PROFILE=lite make up     # everything from scratch
make load                # 60 s of traffic
make chaos N=3 REP=1     # delete the primary database under load
make bad-release         # release a version with 20 % errors and watch it go back
make restore             # destroy the database and restore it from the backup
make down                # delete everything
```

`make help` lists the rest. On small computers, use `lite`: it leaves out Loki, Grafana, Chaos Mesh and the Argo CD interface, but keeps every failure and recovery mechanism ([why](docs/decisiones/0007-perfil-ligero.md)).

## Decisions worth reading

They are written in Spanish.

| Decision | In one line |
|---|---|
| [Overlaps live in PostgreSQL](docs/decisiones/0001-solapamientos-en-postgresql.md) | An exclusion constraint, not a check in the code, makes double booking impossible |
| [Synchronous replication](docs/decisiones/0002-replicacion-sincrona.md) | We prefer refusing a reservation to confirming one that could be lost |
| [30 s to abandon a dead node](docs/decisiones/0003-tolerancia-a-nodos-caidos.md) | The default is 5 minutes |
| [The database is never created automatically](docs/decisiones/0004-la-base-de-datos-no-se-autocorrige.md) | Argo CD recreated it empty and everything looked healthy |
| [Schema changes in two steps](docs/decisiones/0005-cambios-de-esquema.md) | Two versions always run together during a release |
| [The API survives the failover](docs/decisiones/0008-la-api-sobrevive-al-relevo.md) | A readiness probe that checks the database turned a partial failure into a total one |

## Azure

`infra/azure` describes AKS on three zones, a registry, backups and secrets without passwords (workload identity), plus a budget. **It passes `terraform validate`, but it has never been applied**: no Azure figure here is a measurement.

Estimate with Azure's public prices for `spaincentral` (December 2026, pay as you go, USD):

| Item | Per hour |
|---|---|
| 3 × Standard_D2as_v5 | 0.303 |
| 3 × 128 GB P10 system disks | 0.089 |
| AKS free tier infrastructure meter | 0.050 |
| Load balancer (reference price), 2 public IP addresses, basic registry | 0.042 |
| **Total** | **≈ 0.48** |

That is about 12 USD a day. Leaving it on for two weeks would cost about 163 USD, five times the 30 EUR budget. Used in sessions of four hours, eight sessions cost about 16 USD. The budget only sends warnings: `terraform destroy` is what stops the spending.

## Limitations

- `make up` from scratch takes 20 to 40 minutes in `lite`. The last clean installation needed a fix and a second run to finish; after that fix, a complete one in a single run has not been measured yet.
- The nodes share one computer and one disk. Stopping a node is real; losing a data centre is not tested.
- Three repetitions show whether something works, not how often it would fail in a year.
- Load runs for 20 s before each failure, not the 5 minutes the test plan asked for, and the measuring window is 50–170 s.
- In `lite`, Argo CD is paused during the experiments that do not need it, to leave memory to what is being measured.
- The local Git server has no authentication. It is published only on `127.0.0.1`.
- The database depends on the Kubernetes API server. The primary shuts itself down if it cannot renew its lease for about 10 s, so that there are never two. With a single, busy API server that [replaced a healthy primary](docs/informes/2026-12-27-relevo-de-una-primaria-sana.md).
- There are no traces.
- On GitHub, the pipeline tests, scans, publishes and signs the images. Proposing the deployment is written but switched off, because there is no Azure cluster to deploy to.
