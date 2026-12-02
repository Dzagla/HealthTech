# HealthTech Analytics: Reporting Layer (DE04 Lab)

Scaffold only. Every file has comments saying what YOU put in it. Nothing here is a solution.

## Folder map (in the order you work)

| Folder | Lab block | Deliverable |
|---|---|---|
| `00_setup/` | Block 1 | Setup checklist, 8 row counts, your 3 dated sentences |
| `source/` | Block 1 | Bundle files from Evalu8 (docker-compose.yml, load.sql, scale_up.py, CSVs) + schema.sql |
| `01_diagnosis/` | Block 8 | D1: four questions as-is + findings memo |
| `02_reporting_layer/` | Blocks 9-10 | D2: ERD, DDL, load logic, refresh, four questions on your layer |
| `03_measurement/` | Blocks 11-12 | D2: timings at default and 3x scale |
| `04_decisions/` | Block 13 | D3: ADRs + NoSQL memo |
| `05_memo/` | Block 14 | D4: one-page memo to Dr Mensah |
| `06_improvement/` | Block 14 | D5: one improvement, built |
| `07_provider_history/` | Block 10 | Recoverability evidence for provider department history |
| `tests/` | Blocks 10, 14 | Idempotence + race-condition demos, fresh-load end-to-end run |

## Rules (from the brief)
1. Never write to the `clinical` schema. Reporting layer only READS it. Consider a read-only role (see `02_reporting_layer/ddl/00_roles.sql`).
2. No passwords in compose, scripts, reports or commits. Only `.env` (git-ignored).
3. Every timing: median of several warm runs + one cold run, scale factor beside it, plan kept.
4. Measure the real query: `\o /dev/null` + `\timing`. NEVER wrap in `count(*)`, NEVER add LIMIT.
5. Server stays at 1 CPU / 1 GB / defaults. Any setting you change needs an ADR.
6. Read PostgreSQL docs under `/docs/16/`, not `/current/`.
7. Declare AI use in one line in `ai_use_declaration.md`.

## Quick start
```bash
cp .env.example .env          # set POSTGRES_PASSWORD yourself
# copy the Evalu8 bundle into ./source/ (see source/README.md), then:
docker compose -f source/docker-compose.yml --env-file .env up -d
docker compose -f source/docker-compose.yml exec db psql -U healthtech -d healthtech -f /path/in/container/schema.sql
```
(Adjust paths to how the bundle mounts files; follow the bundle's own README.)

## Deadline
Due 18 Feb 2027. Work backwards: put the scaled load (block 11) where you are asleep or at lunch.
