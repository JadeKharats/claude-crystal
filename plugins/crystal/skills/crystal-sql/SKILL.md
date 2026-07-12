---
name: crystal-sql
description: Build SQL queries in Crystal with crystal-db the Kagi way — raw SQL in heredocs, feature-oriented query methods on a DB module, one DB::Serializable struct per query (NonStrict for zero-downtime deploys), enum converters, transaction composition, and schema migrations with micrate. Use this skill whenever Crystal code talks to a database — writing or reviewing queries, designing the structs that hold query results, wiring transactions, mapping enum columns, creating or evolving the database schema (migrations, adding/removing columns), or deciding how to organize data access. If SQL and Crystal are both in the picture, this skill should be active, even if the user never says "crystal-db" or "micrate".
---

# Crystal SQL Skill

This skill guides you through writing SQL in Crystal with `crystal-db`, following the
production practices documented by Kagi ([z64's article](https://hackmd.io/@z64/HyO9TvYTj)).
Raw SQL, no ORM — the database layer is a set of plain functions returning plain structs.

## Philosophy

- **Raw SQL over ORM.** SQL is already a great language for querying. Write it directly,
  keep it visible, keep it copy-pastable into `psql`.
- **Feature-oriented queries, not generic CRUD.** Each query serves one application
  feature. It may read a subset of columns, join tables, or return virtual columns.
  Don't build a generic `user_get` that fetches everything for every caller.
- **Decouple app code from queries.** App code calls `DB.user_get_lite(email)` and
  receives a struct. The SQL underneath can change freely; the compiler tells you
  exactly what breaks.

---

## Setup

```yaml
# shard.yml
dependencies:
  db:
    github: crystal-lang/crystal-db
  pg:                                  # or sqlite3 / mysql
    github: will/crystal-pg
```

```crystal
require "db"
require "pg"

SQL    = DB.open(ENV["DATABASE_URL"])          # primary (writes)
SQL_RR = DB.open(ENV["DATABASE_RR_URL"]? || ENV["DATABASE_URL"])  # read-replica (reads)
```

One constant per target. If there is no read-replica, a single `SQL` is fine — keep the
`db` parameter convention anyway (see below), it costs nothing and enables transactions.

Placeholders are driver-specific: `$1, $2` for PostgreSQL, `?` for SQLite/MySQL.
Examples below use PostgreSQL.

---

## Schema migrations with micrate

Migrations follow the same philosophy as queries: plain SQL files, no DSL.
[micrate](https://github.com/amberframework/micrate) (a Crystal port of goose, used by
Kagi) runs timestamped `.sql` files from `db/migrations/` and tracks the applied version
in the database. It connects through `DATABASE_URL` and works with any crystal-db driver.

Install the CLI (`brew install amberframework/micrate/micrate`), or — preferred for a
project, so the tool is versioned with it — add the shard and compile a runner:

```yaml
# shard.yml
dependencies:
  micrate:
    github: amberframework/micrate
```

```crystal
# src/micrate.cr
require "micrate"
require "pg"          # the driver your project uses

Micrate::DB.connection_url = ENV["DATABASE_URL"]
Micrate::Cli.run
```

```bash
crystal build src/micrate.cr -o bin/micrate
```

### Workflow

```bash
bin/micrate scaffold add_users_table   # creates db/migrations/20260712101530_add_users_table.sql
bin/micrate up                         # apply all pending migrations
bin/micrate status                     # applied vs pending, with timestamps
bin/micrate down                       # revert the most recent migration
bin/micrate redo                       # down + up on the last migration
bin/micrate dbversion                  # current schema version
```

### Migration file format

One file holds both directions, split by annotations:

```sql
-- +micrate Up
CREATE TABLE users (
  id     BIGSERIAL PRIMARY KEY,
  email  VARCHAR NOT NULL UNIQUE
);

-- +micrate Down
DROP TABLE users;
```

micrate splits the file on `;` to send one statement at a time. For statements that
legitimately contain semicolons (plpgsql functions, triggers), fence them:

```sql
-- +micrate Up
-- +micrate StatementBegin
CREATE OR REPLACE FUNCTION touch_updated_at() RETURNS trigger AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;
-- +micrate StatementEnd
```

### Rules

- **Always write the `Down`.** A migration you can't revert isn't a migration, it's a
  ratchet. If a step is genuinely irreversible (data-destroying), say so in a comment
  and make `Down` fail loudly rather than pretend.
- **Never edit an applied migration.** The timestamp has been recorded; edits won't
  re-run. Fix forward with a new migration.
- **Migrations pair with `NonStrict` structs** (see Return types below): *adding* a
  column is always deploy-safe. *Removing or renaming* one needs expand/contract —
  add the new column, deploy code reading both, backfill, then a later migration drops
  the old column once no running binary declares it.

---

## The `DB` module pattern

All queries are static methods on the `DB` module (reopened — `crystal-db` already owns
it). Each query gets its own return struct, declared next to it:

```crystal
module DB
  struct UserLite
    include ::DB::Serializable
    include ::DB::Serializable::NonStrict

    getter id : Int64
    getter email : String
  end

  struct UserFull
    include ::DB::Serializable
    include ::DB::Serializable::NonStrict

    getter id : Int64
    getter email : String
    getter bio : String?
    getter created_at : Time
  end

  def self.user_create(email : String, *, db = SQL) : UserLite
    UserLite.from_rs(db.query(<<-SQL, email)).first
      INSERT INTO users (email)
      VALUES ($1)
      RETURNING id, email
      SQL
  end

  def self.user_get_lite(email : String, *, db = SQL_RR) : UserLite?
    UserLite.from_rs(db.query(<<-SQL, email)).first?
      SELECT id, email FROM users
      WHERE email = $1
      SQL
  end
end
```

Why not methods on a `User` model class? Kagi started that way and walked it back:
model-attached queries push toward "one type to rule them all" (every query forced to
return the full row) and hide which feature owns which query. Flat functions + dedicated
structs keep each query honest about what it reads.

### Naming: big endian

Name after the principal table (usually the `FROM`), then the action:

```
user_create
user_get_lite
user_get_full
user_update_email
subscription_list_active_for_user
```

Sorted alphabetically, queries group by table. Grep for `user_` and you see the whole
surface area of that table.

---

## SQL in heredocs

Always `<<-SQL ... SQL`:

```crystal
def self.user_update_email(id : Int64, email : String, *, db = SQL) : Bool
  r = db.exec(<<-SQL, id, email)
    UPDATE users SET email = $2
    WHERE id = $1
    SQL
  r.rows_affected == 1
end
```

Heredocs trim leading whitespace using the closing `SQL` as the guide, editors
syntax-highlight the content, and multi-line queries stay readable in code and in logs.
Never interpolate values into SQL — parameters only. String interpolation is reserved
for structural fragments that cannot be parameterized (e.g. a validated column name),
and should make you pause every time.

---

## Parameters

**Pass IDs and scalars, not whole objects.** A query that needs `user_id` takes
`user_id : Int64`, not `user : User`. No overloads accepting full objects — callers with
an object can pass `user.id` themselves. This keeps the query's real dependencies visible.

**Every query takes `*, db = SQL` (or `SQL_RR`).** Untyped on purpose: it accepts both
`DB::Database` and `DB::Connection`, which is what makes transaction composition work:

```crystal
# standalone — each call checks out its own connection
DB.order_create(user_id, total)
DB.stock_decrement(item_id)

# composed — same connection, atomic
SQL.transaction do |tx|
  db = tx.connection
  DB.order_create(user_id, total, db: db)
  DB.stock_decrement(item_id, db: db)
end
```

The bare `*` forces `db:` to be named at call sites — a positional connection between
real parameters would be easy to misread. Writes default to `SQL` (primary), reads
default to `SQL_RR` (replica); the default encodes the routing decision once.

---

## Return types

**One `DB::Serializable` struct per query shape.** Structs are cheap; column drift is
not. If two queries genuinely return the same columns, sharing a struct is fine — but
never widen a query's `SELECT` just to reuse an existing struct.

```crystal
struct SubscriptionRow
  include ::DB::Serializable
  include ::DB::Serializable::NonStrict

  getter id : Int64
  getter plan : String
  getter expires_at : Time?
end
```

**Always include `::DB::Serializable::NonStrict`.** Strict mode raises when the result
set has a column the struct doesn't declare. During a rolling deploy, the old binary
runs against the new schema — an added column would crash it. NonStrict ignores unknown
columns, so adding columns is always zero-downtime. (Removing or renaming a column that
a struct declares still requires the expand/contract dance.)

Mapping rules:

- Field name must match the column name (use `SELECT expires_at AS ends_at` or
  `@[DB::Field(key: "ends_at")]` when they differ).
- Nullable column → nilable type (`Time?`). A `NULL` arriving in a non-nilable field
  raises at runtime — the struct is where you encode your real NULL contract.
- Keep structs dumb: getters and trivial derived methods only. A struct method must
  never execute another query — that's a new query function's job.

Retrieving rows:

```crystal
UserLite.from_rs(db.query(sql, arg))          # Array(UserLite)
UserLite.from_rs(db.query(sql, arg)).first?   # UserLite? — single-row queries
```

For ad-hoc scalars/tuples without a struct, `crystal-db`'s typed readers are fine:

```crystal
db.scalar("SELECT count(*) FROM users").as(Int64)
db.query_one("SELECT id, email FROM users WHERE id = $1", id, as: {Int64, String})
```

Reach for a struct as soon as the result crosses a function boundary — anonymous tuples
leak column-order knowledge into callers.

---

## Enum columns

Store enums as integers with explicitly declared values (never rely on implicit
ordering — reordering members would silently corrupt meaning):

```crystal
enum Plan
  Starter    = 0
  Pro        = 1
  Enterprise = 2
end
```

Map them with converters via `@[DB::Field(converter: ...)]`:

```crystal
module EnumInt(EnumT)
  def self.from_rs(rs)
    EnumT.new(rs.read(Int32))
  end
end

module EnumNullInt(EnumT)
  def self.from_rs(rs)
    value = rs.read(Int32?)
    return unless value
    EnumT.new(value)
  end
end

struct SubscriptionRow
  include ::DB::Serializable
  include ::DB::Serializable::NonStrict

  getter id : Int64

  @[DB::Field(converter: EnumInt(Plan))]
  getter plan : Plan
end
```

For columns stored as text, the simple pragmatic converter:

```crystal
module EnumStr(EnumT)
  def self.from_rs(rs)
    EnumT.parse(rs.read(String))
  end
end
```

(The original article reads `Bytes` and matches via a macro-generated `case` to avoid
the `String` allocation — a micro-optimization worth it only on hot paths.)

---

## Writes: confirm impact, don't throw

`UPDATE`/`DELETE` queries return a `Bool` built from `rows_affected`:

```crystal
def self.user_delete(id : Int64, *, db = SQL) : Bool
  r = db.exec(<<-SQL, id)
    DELETE FROM users WHERE id = $1
    SQL
  r.rows_affected == 1
end
```

**No exceptions for logical outcomes.** "User not found" is not exceptional — it's a
value (`nil`, `false`, or an enum/union the caller `case`s over exhaustively, so the
compiler enforces handling). Exceptions are reserved for what is actually exceptional:
connection loss, protocol errors, the database being down.

```crystal
case result = DB.user_get_lite(email)
in UserLite then greet(result)
in Nil      then render_signup
end
```

---

## Red flags to watch for

| Signal | What it means |
|--------|--------------|
| String interpolation in SQL | Injection risk — use `$1` parameters |
| `SELECT *` feeding a struct | Column drift will bite; select exactly the struct's fields |
| Struct without `NonStrict` | Next added column breaks rolling deploys |
| Query method on a model class | Coupling query shape to one god-type — move it to `DB` |
| Struct method running a query | Hidden N+1 — promote it to a named query function |
| `raise "not found"` for a missing row | Logical outcome as exception — return `nil`/enum instead |
| No `db` parameter on a query | Can't compose into a transaction later |
| Enum without explicit values | A reorder silently rewrites the meaning of stored data |
| Schema change without a migration file | Environments drift — every change goes through `db/migrations/` |
| Migration with an empty or missing `Down` | Can't revert a bad deploy — write the reverse or fail loudly |
| Editing an already-applied migration | It will never re-run — fix forward with a new migration |
| `DROP COLUMN` in the same release as the code change | Rolling deploy breaks — expand/contract over two releases |

---

## Checklist before committing

- [ ] Every query is a `self.` method on `DB`, named big-endian after its table
- [ ] SQL in `<<-SQL` heredocs, values passed as parameters
- [ ] Every query has `*, db = SQL` / `SQL_RR` with the right read/write default
- [ ] Every result struct includes `Serializable` **and** `NonStrict`
- [ ] Nilable fields match actually-nullable columns
- [ ] `UPDATE`/`DELETE` return `Bool` from `rows_affected`
- [ ] No exceptions for logical outcomes
- [ ] Schema changes are micrate migrations with a working `Down`, applied with `micrate up`
- [ ] `crystal spec` green — query functions are testable against a real (or SQLite) database
