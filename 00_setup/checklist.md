<!--
  WHAT GOES HERE: tick these off as you go (copied from Start Here ch.6). Evidence beats ticks:
  paste the command output or a number beside each item.
-->

# Setup checklist

- [✅] Read all of Start Here
- [✅] `docker --version` works
- [✅] `.env` created from `.env.example`, own password set, still git-ignored (`git check-ignore .env`)
- [✅] `docker compose ps` shows `db` healthy
- [ ] schema.sql and load.sql both ran without error
- [ ] Eight row counts recorded in `row_counts.md`
- [ ] `pip install pandas` done (needed for scale_up.py, block 11)
- [ ] Evalu8: brief read end to end
- [ ] Five shared templates read (ADR, data findings, client memo, improvement, measurement report)
- [ ] `three_sentences.md` written and dated BEFORE reading further
- [ ] 14 study blocks mapped onto calendar; deadline 18 Feb 2027 marked
- [ ] Scaled load (block 11) scheduled for a time you are NOT working
- [ ] Server confirmed: PostgreSQL 16.15, 1 CPU, 1 GB, shared_buffers=128MB (`SHOW server_version; SHOW shared_buffers;`)
