.PHONY: help up load down clean test lint tf-test alerts-test deploy-test check drills lock

help:
	@echo "make up          start app + monitoring locally"
	@echo "make load        add background traffic"
	@echo "make down        stop everything (keeps data); make clean also deletes data"
	@echo "make check       run every test and linter (same as CI, except the image scan)"
	@echo "make drills      run all local failure drills (about 25 minutes)"
	@echo "make lock        regenerate app/requirements*.lock after editing requirements*.in"

up:
	docker compose up -d --build
	@echo "app http://localhost:8000  grafana http://localhost:3000  prometheus http://localhost:9090"

load:
	docker compose --profile load up -d loadgen

down:
	docker compose --profile load down

clean:
	docker compose --profile load down -v

lint:
	cd app && ruff check . ../tools ../monitoring/alert-sink && ruff format --check . ../tools ../monitoring/alert-sink
	shellcheck scripts/*.sh scripts/tests/*.sh drills/*/*.sh

test:
	cd app && pytest -q

tf-test:
	cd infra/terraform && terraform fmt -check -recursive && terraform init -backend=false -input=false >/dev/null && terraform validate && terraform test

alerts-test:
	cd monitoring/prometheus && promtool check config prometheus.yml && promtool test rules tests/alerts_test.yml
	amtool check-config monitoring/alertmanager/alertmanager.yml

deploy-test:
	bash scripts/tests/deploy_test.sh

check: lint test tf-test alerts-test deploy-test

drills:
	bash drills/local/01-database-outage.sh
	bash drills/local/02-error-spike.sh
	bash drills/local/03-latency.sh
	bash drills/local/04-app-crash.sh
	bash drills/local/05-backup-restore.sh

lock:
	cd app && pip-compile -q --generate-hashes --allow-unsafe --strip-extras --no-emit-index-url -o requirements.lock requirements.in
	cd app && pip-compile -q --generate-hashes --allow-unsafe --strip-extras --no-emit-index-url -o requirements-dev.lock requirements.in requirements-dev.in
