---
name: crystal-api-init
description: Scaffold a new Crystal HTTP API with action-controller ~> 8.0, using the spider-gazelle reference template — project structure, built-in CLI (bind/port/workers/routes/docs/health-check), config/constants/controller layout, static multi-stage Dockerfile (FROM scratch), controller specs, OpenAPI generation. Use this skill whenever the user wants to create, init, or bootstrap a Crystal API, REST service, web service, or microservice, mentions spider-gazelle or action-controller, or asks how to add controllers/routes/endpoints to such a project. If a new Crystal HTTP service is being started, this skill should be active.
---

# Crystal API Init Skill

This skill scaffolds a Crystal HTTP API the way the
[spider-gazelle template](https://github.com/spider-gazelle/spider-gazelle) does it, on
[action-controller](https://github.com/spider-gazelle/action-controller) `~> 8.0`:
annotation-based routing with typed params, a real CLI, structured logging with request
IDs, OpenAPI docs generated from the code, and a `FROM scratch` static container image.

A complete, working project template lives in `assets/template/` next to this file.
Scaffold by **copying it**, then customizing — don't regenerate the files from memory,
the template encodes details that are easy to get subtly wrong (boot order, handler
order, static build flags).

## Project structure

```
my-api/
├── shard.yml                    # action-controller ~> 8.0, target bin/app
├── shard.override.yml           # empty; used to pin transitive deps when needed
├── Dockerfile                   # multi-stage: alpine build → FROM scratch runtime
├── docker-compose.yml           # works with podman-compose
├── .github/workflows/ci.yml     # format check + specs on latest & nightly
├── src/
│   ├── app.cr                   # entrypoint: CLI parsing, then server boot
│   ├── config.cr                # requires, handler stack, logging, sessions
│   ├── constants.cr             # NAME, VERSION, env-driven settings
│   ├── controllers/
│   │   ├── application.cr       # App::Base — shared filters, responders, error handlers
│   │   └── welcome.cr           # example controller — rename to your domain
│   └── models/                  # plain structs / DB layer
├── spec/
│   ├── spec_helper.cr           # action-controller/spec_helper + app config
│   └── welcome_spec.cr          # unit + HTTP-level controller specs
└── www/                         # optional static files (served if directory exists)
```

## Scaffolding steps

1. Copy everything from `assets/template/` into the new project directory
   (including dotfiles: `.gitignore`, `.github/`).
2. Customize — every point, don't skip:
   - `shard.yml` → `name:` (kebab-case project name).
   - `src/constants.cr` → `NAME` constant (used in the log source, version banner,
     OpenAPI title). `VERSION` is read from `shard.yml` at compile time via a macro —
     leave it.
   - `src/constants.cr` → `COOKIE_SESSION_KEY` and **`COOKIE_SESSION_SECRET`**: the
     template ships a publicly-known default secret. Generate a real one:
     `crystal eval 'puts Random::Secure.hex(32)'` — and read it from the environment
     in production. If the API is stateless (no session cookies), this still must not
     stay at the default.
   - `src/controllers/welcome.cr` → rename file and class to the first real resource.
   - Env var prefix `SG_` (`SG_ENV`, `SG_SERVER_PORT`…): keep it, or rename
     consistently across `constants.cr`, `Dockerfile` and `docker-compose.yml`.
3. `shards install`, then verify the skeleton before writing any feature code:

```bash
crystal spec                       # template specs pass
crystal build src/app.cr -o bin/app
./bin/app --routes                 # routes print, nothing binds
```

## Boot order — why app.cr looks the way it does

`src/app.cr` parses CLI options **before** `require "./config"`. This is deliberate:
`--routes`, `--version` and `--docs` must work without connecting to databases or
external services (config is where those connections belong). Keep that order when
adding initialization. Inside `config.cr`, controllers are required **before**
`action-controller/server` — the server builds its routing tree from the controllers
already loaded. Breaking either order produces confusing "no routes" failures.

## The built-in CLI

The compiled binary is operational tooling, not just a server:

| Flag | Effect |
|------|--------|
| `-b HOST` / `-p PORT` | Bind address and port (defaults from `SG_SERVER_HOST`/`SG_SERVER_PORT`) |
| `-w COUNT` | Cluster: forks COUNT processes sharing the port |
| `-r, --routes` | Print the routing table and exit |
| `-v, --version` | Print `NAME vVERSION` and exit |
| `-c URL, --curl=URL` | Health check: exit 0 if URL answers < 500 — used by the container HEALTHCHECK |
| `-d, --docs [-f FILE]` | Generate OpenAPI YAML from the code and exit |

At runtime, `kill -s USR1 $PID` toggles trace-level logging without a restart.

## Controllers with action-controller 8

Every controller inherits `App::Base` (in `application.cr`), which provides: a
per-request `X-Request-ID` (propagate it to upstream services in microservice setups),
content negotiation responders (JSON by default, YAML registered), and handlers turning
param/media-type errors into structured 4xx responses.

```crystal
class App::Books < App::Base
  base "/api/books"

  # Path params bind by name, converted to the declared type.
  # A bad value (e.g. "abc" for UInt64) → 400 handled in App::Base.
  @[AC::Route::GET("/:id")]
  def show(id : UInt64) : Book
    Book.find(id) || raise AC::Error::NotFound.new("book #{id}")
  end

  # Unbound params come from the query string; defaults make them optional.
  @[AC::Route::GET("/")]
  def index(limit : Int32 = 20, offset : Int32 = 0) : Array(Book)
    Book.page(limit, offset)
  end

  # Body param: annotate with :body — parsed from JSON into the type.
  @[AC::Route::POST("/", body: :book, status_code: HTTP::Status::CREATED)]
  def create(book : Book) : Book
    book.save!
  end

  # Multiple annotations = multiple routes to one action
  @[AC::Route::GET("/:id/hex", config: {id: {base: 16}})]
  def show_hex(id : UInt64) : Book
    show(id)
  end

  # WebSocket: first param is always the socket
  @[AC::Route::WebSocket("/:id/watch")]
  def watch(socket, id : UInt64)
    socket.on_message { |msg| socket.send msg }
    socket.on_close { Log.debug { "closed" } }
  end
end
```

Return values (not `render` calls) are the primary way to respond: the returned object
is serialized by the responder matching the `Accept` header, and it's what the OpenAPI
generator uses to document response schemas. Give every action an explicit return type —
it's the API contract.

Cross-cutting behaviour goes on `App::Base`:

```crystal
@[AC::Route::Filter(:before_action)]        # filters can render/raise to halt the route
def ensure_authenticated
  render :unauthorized unless cookies["user"]?
end

@[AC::Route::Exception(Book::NotFound, status_code: HTTP::Status::NOT_FOUND)]
def book_not_found(error) : AC::Error::ContentResponse
  AC::Error::ContentResponse.new error: error.message.as(String)
end
```

## Specs

`action-controller/spec_helper` gives two levels (see `spec/welcome_spec.cr`):

```crystal
# Unit: instantiate the controller, call methods directly
welcome = App::Welcome.spec_instance(HTTP::Request.new("GET", "/"))
welcome.set_date_header.should contain("GMT")

# HTTP: full middleware stack, no real socket
client = AC::SpecHelper.client
result = client.get("/", headers: HTTP::Headers{"Accept" => "application/yaml"})
result.status_code.should eq 200
```

Prefer the HTTP level for routing/serialization contracts, the unit level for logic in
filters and helpers. TDD applies here as everywhere — see the `crystal-tdd` skill.

## Running and shipping

```bash
# Dev
crystal run src/app.cr             # or: shards build && ./bin/app
./bin/app -w 4                     # clustered, 4 processes

# Container (Podman)
podman build -t my-api .
podman run -d -p 3000:3000 -e SG_ENV=production my-api
podman-compose up -d               # docker-compose.yml is compatible
```

The Dockerfile is two-stage: an Alpine build stage compiles `--production --release`,
extracts the binary's shared-library dependencies, and generates `openapi.yml`; the
runtime stage is `FROM scratch` — binary, libs, CA certs, tzdata, `/etc/passwd` for the
unprivileged `appuser`, nothing else. The HEALTHCHECK reuses the binary itself
(`/app -c http://127.0.0.1:3000/`) — point it at a real route if `/` moves.

On Apple Silicon, `podman build` produces an ARM64 image; add
`--platform linux/amd64` when the deployment target is x86_64.

## OpenAPI

Docs are generated from code — route annotations, typed params, return types, and the
doc comments right above each action (write them, they become descriptions):

```bash
./bin/app --docs --file=openapi.yml
```

The Docker build does this automatically and the template's `/openapi` route serves the
file. Regenerate in CI if you publish the spec.

## Database access

If the API needs a database, don't reach for an ORM — follow the `crystal-sql` skill:
raw SQL query functions on a `DB` module, `DB::Serializable` structs, micrate
migrations. `src/models/` holds the structs; queries stay on `DB`.

## Checklist after scaffolding

- [ ] `shard.yml` name and `constants.cr` NAME customized
- [ ] `COOKIE_SESSION_SECRET` replaced (never the template default)
- [ ] Welcome controller renamed to a real resource
- [ ] `crystal spec` green, `crystal tool format --check` clean, `ameba` clean
- [ ] `./bin/app --routes` shows the expected routing table
- [ ] `./bin/app --docs` generates valid OpenAPI (action return types are explicit)
- [ ] `podman build` succeeds and the container answers its HEALTHCHECK
