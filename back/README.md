# Praxis backend

The backend uses Supabase Auth to validate learner bearer tokens. Learner
profile, ikigai, session, and resume endpoints reject learner IDs that do not
match the authenticated user. The `/api` assistant endpoint also requires a
valid learner token; the Next.js runtime forwards the signed-in user's session.
Do not expose the Supabase service key to the browser.

The API and frontend must use the same Supabase project. Configure
`SUPABASE_URL` and `SUPABASE_SERVICE_KEY` on the backend, and the frontend's
Supabase URL and anonymous key. Configure `NEXT_PUBLIC_BACKEND_URL` for the
learner API and `LANGGRAPH_URL` for the server-side assistant connection.

## Database recovery

`../supabase/schema.sql` is a schema snapshot, not the remote migration history
or seed data. `db/schema_generalization.sql` is an incremental script, not a
clean-database bootstrap. Before deploying schema changes or relying on a
restore, reconcile the authoritative migration history and source data with the
live database, restore them in staging, and test a clean rebuild.

The new generated-content defaults migration is in `../supabase/migrations/`.
It does not retroactively approve or repair existing items; review those rows
before validating its new constraints. Do not apply it to a linked project until
the migration history has been reconciled.

Import expert-authored text seeds from the backend directory with:

```sh
uv run -m db.seed_pipeline /path/to/seeds
```

Each item must have a stable `SEED_ID`, skill, step, subject, difficulty, and
discrimination headers, and question, answer, and explanation sections; see
`db/seed_parser.py` for the format. Preserve existing IDs when updating items.
Duplicate IDs or invalid items fail before writing. Database writes occur in
batches, so an error can leave earlier batches committed; after correcting the
error, rerun with the same IDs.

## Remaining release blockers

Seed, chain, and legacy cache lookups no longer retry without curriculum scope.
The supplied snapshot's `content_cache` lacks the legacy item-cache columns,
so those legacy cache methods will fail explicitly until reconciled with the
deployed schema; generated-item release uses a separate path.

Automatic behavioral observation and behavior-based competency scoring are
paused pending consent controls. Historical observations, competency scores,
and checkpoints are not removed. Bonus shields for extra sessions are paused
until a reliable session count replaces the old behavioral-observation proxy.
Assessment prompts now explain placement rather than concealing it.

The existing coaching mastery update is not an atomic, idempotent attempt ledger.
New automatic mastery awards are paused; existing mastery records are preserved.
The coaching engine uses ten prompt levels while the database stores five.
Its interim conversion treats ambiguous level 5 as assisted, not independent;
unify prompt-level semantics before relying on independent-response counts.
Do not treat mastery or the generated-content tables as fully release-gated
until the deployed schema and migration history are available, transactional
attempt recording and trusted content promotion are implemented, and existing
records are reviewed. Authentication and agent isolation must also be tested
against the deployed Supabase and frontend configuration.