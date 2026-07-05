# crytic — Command Reference

## Installation

```yaml
# shard.yml
development_dependencies:
  crytic:
    github: hanneskaeufler/crytic
    version: ~> 0.10.0
```

```bash
shards install          # installs to lib/, binary to bin/crytic
./bin/crytic --version
```

---

## CLI flags

```bash
./bin/crytic [options]

--subject FILE          Source file to mutate (repeatable)
--spec-files GLOB       Spec file(s) to run (repeatable, supports globs)
--threshold N           Minimum mutation score 0–100 (default: 0, no threshold)
--reporter FORMAT       Output format: text (default), json, junit
--no-color              Disable ANSI colors in output
--version               Print version and exit
--help                  Print help
```

### Examples

```bash
# Single file + its spec
./bin/crytic --subject src/order.cr --spec-files spec/order_spec.cr

# Multiple subjects
./bin/crytic \
  --subject src/order.cr \
  --subject src/order_line.cr \
  --spec-files spec/order_spec.cr \
  --spec-files spec/order_line_spec.cr

# Full project with threshold
./bin/crytic --threshold 75

# JSON output for CI artifact
./bin/crytic --reporter json > mutation-report.json 2>&1

# JUnit output for CI test aggregation
./bin/crytic --reporter junit > mutation-results.xml 2>&1
```

---

## Configuration file (`.crytic`)

crytic looks for `.crytic` in the project root.

```yaml
# .crytic
threshold: 75

subject_files:
  - src/**/*.cr

spec_files:
  - spec/**/*_spec.cr

excludes:
  - src/cli.cr              # entry points, not domain logic
  - src/generated/**        # generated code
  - src/config.cr           # config structs, no logic to mutate
```

**Precedence:** CLI flags override `.crytic` values.

---

## Mutation operators

crytic applies these mutations (subset — varies by version):

| Operator | Example |
|----------|---------|
| `BoolLiteralFlip` | `true` → `false` |
| `IntLiteralChange` | `5` → `6`, `0` → `1` |
| `FloatLiteralChange` | `3.14` → `3.15` |
| `StringLiteralChange` | `"foo"` → `""` |
| `AndOrSwap` | `&&` → `\|\|` |
| `NilableMutation` | removes nil guard |
| `ReturnValueMutation` | changes return expression |

crytic does **not** mutate:
- Comments
- Lines with `# crytic:disable`
- Files listed in `excludes`

---

## Inline suppression

```crystal
# Skip one line
result = "log: #{event}" # crytic:disable

# Skip a method (annotate the def line)
def irrelevant_display_method # crytic:disable
  ...
end
```

---

## Exit codes

| Code | Meaning |
|------|---------|
| `0` | Score ≥ threshold (or no threshold set) |
| `1` | Score < threshold |
| `2` | Suite fails (specs must be green before running crytic) |

---

## Incremental run script (git diff)

```bash
#!/usr/bin/env bash
# scripts/mutation-incremental.sh
set -euo pipefail

BASE=${1:-origin/main}
THRESHOLD=${2:-75}

CHANGED=$(git diff --name-only "$BASE"...HEAD | grep '^src/.*\.cr$' || true)

if [ -z "$CHANGED" ]; then
  echo "No Crystal source files changed."
  exit 0
fi

echo "Running crytic on: $(echo $CHANGED | tr '\n' ' ')"

SUBJECTS=$(echo "$CHANGED" | awk '{print "--subject " $0}')
SPECS=$(echo "$CHANGED" | \
  sed 's|^src/||' | \
  sed 's|\.cr$|_spec.cr|' | \
  awk '{print "--spec-files spec/" $0}')

./bin/crytic $SUBJECTS $SPECS --threshold "$THRESHOLD"
```

Usage: `bash scripts/mutation-incremental.sh origin/main 75`
