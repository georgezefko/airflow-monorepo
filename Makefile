-include .env
export
DBT = docker compose exec -T -w /opt/airflow/repo airflow-worker /home/airflow/dbt-venv/bin/dbt
AIRFLOW = docker compose exec -T airflow-scheduler airflow
DAGS ?= platform_dbt sales_dbt marketing_dbt
TRIGGER ?= platform_dbt

.DEFAULT_GOAL := help
.PHONY: help all up down parse test run dbt-debug dbt-build gantt hotfix

help:  ## Show the available commands
	@grep -E '^[a-z-]+:.*##' $(MAKEFILE_LIST) | sed -E 's/:.*## /: /'

all: up test run  ## Start Airflow, run the tests, and trigger the DAGs

up:  ## Build the image and start Airflow
	docker compose up -d --build --wait

down:  ## Stop Airflow and keep its metadata
	docker compose down

parse:  ## Check the dbt project parses (Airflow lists models itself with dbt ls)
	uv run dbt parse

test:  ## Run the DAG tests (needs make up)
	docker compose exec -T -w /opt/airflow/repo airflow-worker python -m pytest tests -q -p no:cacheprovider

# ponytail: triggers without waiting for the result, watch the run in the UI
run:  ## Unpause the DAGs and trigger one (needs make up), e.g. make run TRIGGER=sales_dbt
	$(AIRFLOW) dags reserialize
	@for dag in $(DAGS); do \
	        $(AIRFLOW) dags unpause $$dag || exit 1; \
	done
	$(AIRFLOW) dags trigger $(TRIGGER)

dbt-debug:  ## Check the BigQuery connection from the container (needs make up)
	$(DBT) debug

dbt-build:  ## Run dbt build in the container (needs make up), e.g. make dbt-build s=tag:sales
	$(DBT) build $(if $(s),--select $(s))

gantt:  ## Draw the last dbt run as a timeline
	python3 scripts/gantt.py

# marketing-v1.4.1 -> team marketing, branch hotfix/marketing-1.4.x (docs/release-flow.md)
HOTFIX_TEAM = $(firstword $(subst -v, ,$(TAG)))
# The branch's release-please config lists only this team, with its fixes under "Hotfix"
HOTFIX_BRANCH = hotfix/$(HOTFIX_TEAM)-$(basename $(lastword $(subst -v, ,$(TAG)))).x

hotfix:  ## Start a hotfix branch from a release tag, e.g. make hotfix TAG=marketing-v1.4.1
	@test -n "$(TAG)" || { echo "usage: make hotfix TAG=<team>-v<version>"; exit 1; }
	git fetch origin main --tags
	git switch -c $(HOTFIX_BRANCH) $(TAG)
	git checkout origin/main -- .github/workflows
	jq --arg p teams/$(HOTFIX_TEAM) '.packages |= {($$p): .[$$p]} | ."changelog-sections" = [{"type": "fix", "section": "Hotfix"}, {"type": "revert", "section": "Reverts"}]' \
	  release-please-config.json > release-please-config.json.new
	mv release-please-config.json.new release-please-config.json
	git commit -q -m "ci: hotfix branch for $(HOTFIX_TEAM): main's workflows, only its release" -- .github/workflows release-please-config.json
	@echo "Next: git push -u origin $(HOTFIX_BRANCH)"