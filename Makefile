# Convenience wrappers. Assumes the Evalu8 bundle lives in ./source and compose service is "db".
# Passwords are never typed here: psql runs INSIDE the container via `docker compose exec`.

include .env
export

COMPOSE = docker compose -f source/docker-compose.yml --env-file .env
PSQL    = $(COMPOSE) exec -T $(DB_SERVICE) psql -U $(POSTGRES_USER) -d $(POSTGRES_DB) -v ON_ERROR_STOP=1

.PHONY: up down ps psql source reporting refresh layer-from-scratch

up:        ## start PostgreSQL 16
	$(COMPOSE) up -d
ps:
	$(COMPOSE) ps
down:
	$(COMPOSE) down
psql:      ## interactive shell
	$(COMPOSE) exec $(DB_SERVICE) psql -U $(POSTGRES_USER) -d $(POSTGRES_DB)

source:    ## (re)load the clinical extract. TODO: confirm how the bundle mounts schema.sql/load.sql
	$(PSQL) -f /docker-entrypoint-initdb.d/schema.sql   # TODO adjust path to the bundle's mount
	$(PSQL) -f /docker-entrypoint-initdb.d/load.sql     # prints 8 row counts: record them

reporting: ## build the reporting layer DDL, in order
	@for f in 02_reporting_layer/ddl/*.sql; do echo ">> $$f"; $(PSQL) < $$f; done

refresh:   ## run the full refresh (must be safe to run twice)
	$(PSQL) < 02_reporting_layer/load/90_refresh_all.sql

layer-from-scratch: source reporting refresh  ## the "fresh load end to end" proof (block 14)
