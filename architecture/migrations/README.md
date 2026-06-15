# Schema migrations

Numbered, append-only SQL files. Apply in numeric order against the shared
Supabase Postgres instance.

Naming: `0001_init.sql`, `0002_add_<thing>.sql`, `0003_alter_<thing>.sql`, ...

The canonical human-readable snapshot lives in `../schema.sql`. When you add
a migration, also update `schema.sql` so a reader can see the full current
shape without replaying history.

Medusa's tables are NOT managed here — Medusa's own migrator owns
`products`, `orders`, `customers`.
