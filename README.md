# Resilient platform

A small reservations API and, above all, the platform around it: it survives losing a Pod, a node or the primary database, and rolls back a bad release by itself. Every claim below comes with the script that measures it.

It is the first of three connected projects. The second one, `secure-platform`, attacks and hardens this platform. The third one, `realtime-data-pipeline`, turns changes like these into analytics.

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

Measured on a **2017 laptop with 2 cores**, with four Kubernetes nodes inside one virtual machine, at 10 requests per second. Latency describes the laptop; the number of errors, lost reservations and recovery times describe the design. All three repetitions are published, not the best one.

<!-- RESULTS -->

The method, the raw definition of each metric and the earlier (worse) measurements are in [results](results/README.md). The best story is [why the API took longer to recover than PostgreSQL](docs/informes/2026-12-26-relevo-de-la-primaria.md).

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
| [The database does not self-heal from Git](docs/decisiones/0004-la-base-de-datos-no-se-autocorrige.md) | A mistaken commit must not delete it |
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

- The four nodes share one computer and one disk. Stopping a node is real; losing a data centre is not tested.
- Three repetitions show whether something works, not how often it would fail in a year.
- Load runs for 20 s before each failure, not the 5 minutes the test plan asked for, and the measuring window is 50–170 s.
- In `lite`, Argo CD is paused during the experiments that do not need it, to leave memory to what is being measured.
- The local Git server has no authentication. It is published only on `127.0.0.1`.
- There are no traces, and the CI workflows have never run on GitHub.
