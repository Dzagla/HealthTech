# Convenience wrappers. Assumes the Evalu8 bundle lives in ./source and compose service is "db".
# Passwords are never typed here: psql runs INSIDE the container via `docker compose exec`.

ifneq (,$(wildcard .env))
include .env
export
endif

SVC     ?= $(if $(DB_SERVICE),$(DB_SERVICE),db)
COMPOSE  = docker compose -f source/docker-compose.yml --env-file .env
PSQL     = $(COMPOSE) exec -T $(SVC) psql -U $(POSTGRES_USER) -d $(POSTGRES_DB) -X -v ON_ERROR_STOP=1

.PHONY: check-env up down ps psql source reporting refresh layer-from-scratch

check-env:
	@test -f .env || { echo "ERROR: .env not found in repository root. Run: cp source/.env.example .env"; exit 1; }

up: check-env        ## start PostgreSQL 16.16
	$(COMPOSE) up -d

ps: check-env
	$(COMPOSE) ps

down: check-env
	$(COMPOSE) down

psql: check-env      ## interactive shell
	$(COMPOSE) exec $(SVC) psql -U $(POSTGRES_USER) -d $(POSTGRES_DB)

source: check-env    ## (re)load the clinical extract
	$(PSQL) -f /schema.sql
	$(PSQL) -f /load.sql

reporting: check-env ## build the reporting layer DDL, in order
	@for f in 02_reporting_layer/ddl/*.sql; do echo ">> $$f"; $(PSQL) < $$f; done

refresh: check-env   ## run full refresh via 90_refresh_all.sql (exits non-zero on error or skipped_locked)
	$(COMPOSE) cp 02_reporting_layer $(SVC):/tmp/
	$(COMPOSE) exec -T $(SVC) psql -U $(POSTGRES_USER) -d $(POSTGRES_DB) -X -v ON_ERROR_STOP=1 -f /tmp/02_reporting_layer/load/90_refresh_all.sql

layer-from-scratch: source reporting refresh  ## the "fresh load end to end" proof
