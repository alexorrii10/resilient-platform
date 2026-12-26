.DEFAULT_GOAL := help
.PHONY: help tools up down test lint load limit release bad-release chaos restore database status grafana

help:  ## Shows this help
	@awk -F':.*## ' '/^[a-z-]+:.*## /{printf "  %-13s %s\n", $$1, $$2}' $(MAKEFILE_LIST)
tools:  ## Downloads the pinned tools into .tools/
	@scripts/tools.sh
up:  ## Creates everything from scratch (PROFILE=lite on small computers)
	@scripts/up.sh
down:  ## Deletes everything
	@scripts/down.sh
test:  ## API tests against a real PostgreSQL
	@scripts/test.sh
lint:  ## Format and static analysis
	@.venv/bin/ruff check app tests && .venv/bin/ruff format --check app tests
load:  ## 60 s of load (RATE=20)
	@bash -c '. scripts/env.sh; k6 run --no-usage-report -e RATE=$${RATE:-20} --console-output /dev/null tests/load/reservations.js'
limit:  ## Increases the load until the objectives are broken
	@bash -c '. scripts/env.sh; k6 run --no-usage-report -e STAGES=$${STAGES:-25,50,75,100} --console-output /dev/null tests/load/reservations.js'
release:  ## Releases the current code as a canary
	@scripts/release.sh
bad-release:  ## Releases a version that must be rolled back
	@scripts/release.sh --bad
chaos:  ## Runs one experiment: make chaos N=3 REP=1
	@tests/chaos/run.sh $(N) $(or $(REP),1)
restore:  ## Destroys the database and restores it from the backup
	@tests/chaos/07-restore.sh
database:  ## Applies the changes of the database manifests (never automatic)
	@bash -c '. scripts/env.sh; sync_app database'
status:  ## State of the applications and the rollout
	@bash -c '. scripts/env.sh; kubectl -n argocd get applications; kubectl -n $$NS get rollout,pods,cluster'
grafana:  ## Prints the generated Grafana password
	@bash -c '. scripts/env.sh; kubectl -n monitoring get secret grafana-admin -o jsonpath="{.data.password}" | base64 -d; echo'
