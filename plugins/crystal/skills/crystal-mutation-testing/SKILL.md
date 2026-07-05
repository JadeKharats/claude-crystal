---
name: crystal-mutation-testing
description: Guide writing, running, and analysing mutation testing on Crystal projects with crytic. Activate this skill whenever the user mentions mutation testing, mutants, crytic, wants to evaluate or strengthen a Crystal spec suite, talks about test quality (not just coverage), wonders why a spec passes but feels weak, asks about CI quality gates for Crystal, or uses words like "tuer les mutants", "score de mutation", "survivants" — even if they never say "mutation testing" explicitly. If Crystal specs and quality are in the picture, this skill should be active.
---

# Crystal Mutation Testing with crytic

Coverage tells you which lines were executed. Mutation testing tells you whether your assertions would catch a bug. These are different questions. A spec can cover a line without asserting anything meaningful about it — mutation testing finds those gaps.

This skill covers two modes:
- **Dev loop / MR** — incremental run on changed files, fast feedback, CI gate
- **Reference run** — full project, periodic baseline, trend tracking

---

## Installation

Add crytic as a development dependency in `shard.yml`:

```yaml
development_dependencies:
  crytic:
    github: hanneskaeufler/crytic
    version: ~> 0.10.0
```

```bash
shards install
# binary lands in bin/crytic (via asdf-managed Crystal)
```

Verify:
```bash
./bin/crytic --version
```

---

## Running crytic

### Targeted run (recommended for dev loop)

Focus on one source file and its spec:

```bash
./bin/crytic \
  --subject src/payment/calculator.cr \
  --spec-files spec/payment/calculator_spec.cr
```

Multiple subjects:
```bash
./bin/crytic \
  --subject src/order.cr \
  --subject src/order_line.cr \
  --spec-files spec/order_spec.cr \
  --spec-files spec/order_line_spec.cr
```

### Full project run

```bash
./bin/crytic
# uses .crytic config if present, otherwise discovers src/**/*.cr + spec/**/*_spec.cr
```

### Configuration file (`.crytic`)

```yaml
# .crytic
threshold: 75
subject_files:
  - src/**/*.cr
spec_files:
  - spec/**/*_spec.cr
excludes:
  - src/cli.cr          # entry point, not worth mutating
  - src/generated/**    # generated code
```

See `references/crytic-commands.md` for the full flag reference.

---

## Incremental vs full strategy

### Incremental — for MR and dev loop

**When:** every commit/MR, every time you touch a source file.

**Why:** fast (seconds instead of minutes), gives signal exactly where you worked.

**How:** run crytic only on files modified in the current branch:

```bash
# files changed vs main
CHANGED=$(git diff --name-only origin/main...HEAD | grep '^src/.*\.cr$')

if [ -z "$CHANGED" ]; then
  echo "No Crystal source files changed, skipping mutation testing"
  exit 0
fi

SUBJECT_FLAGS=$(echo "$CHANGED" | sed 's/^/--subject /')
SPEC_FLAGS=$(echo "$CHANGED" | \
  sed 's|^src/||' | \
  sed 's|\.cr$|_spec.cr|' | \
  sed 's|^|--spec-files spec/|')

./bin/crytic $SUBJECT_FLAGS $SPEC_FLAGS --threshold 75
```

**Threshold on MR:** enforce that new/modified code reaches the project baseline (e.g. 75%). Don't retroactively penalise old code.

### Full run — for baseline and trend

**When:** weekly scheduled CI job, before a release, when onboarding mutation testing for the first time.

**Why:** gives the global picture, catches regressions across the codebase, establishes the trend.

**Threshold on full run:** set lower than the MR threshold (e.g. 60–65%) to avoid blocking CI while the team improves older code incrementally.

**Don't run the full project on every MR** — it is slow and blocks the pipeline for no additional signal vs the incremental run.

---

## Reading the report

```
Mutation score: 78% (47 killed, 13 survived, 2 timeout, 1 errored)

Survived mutants:
  src/order.cr:42  BoolLiteralFlip   `premium?` → `!premium?`
  src/order.cr:67  IntLiteralChange  `threshold = 5` → `threshold = 6`
  ...
```

| Status | Meaning | Counts toward score? |
|--------|---------|---------------------|
| **Killed** | At least one spec failed → mutation detected | Yes (numerator) |
| **Survived** | All specs still pass → weakness found | Yes (denominator) |
| **Timeout** | Mutation caused an infinite loop | Counted as killed |
| **Errored** | Mutation caused a compile error | Counted as killed |

**Score = killed / (killed + survived)**

Timeout and errored are excluded from the denominator — they don't indicate a test weakness.

---

## Triage workflow for surviving mutants

Not every surviving mutant is a problem. Work through each one with this decision tree (full version in `references/triage-decision-tree.md`):

```
Mutant survived
│
├─ Does the mutation change observable behaviour?
│   │
│   ├─ NO → Equivalent mutant (e.g. x + 0 → x + 1 in dead branch)
│   │        → Document with # crytic:disable on that line and move on
│   │
│   └─ YES
│       │
│       ├─ Is there already a spec that SHOULD catch this?
│       │   │
│       │   ├─ YES → Missing assertion
│       │   │        → Add .should eq / .should be_false / expect_raises
│       │   │
│       │   └─ NO → Is this behaviour worth specifying?
│       │           │
│       │           ├─ YES → Missing spec → write a new `it` block
│       │           │
│       │           └─ NO → Low-value mutant (e.g. log message wording)
│       │                    → Document, skip, or exclude the line
```

### Suppression

To skip a specific line:
```crystal
def log_message(event : Symbol) : String
  "Event received: #{event}" # crytic:disable
end
```

To exclude a file from all mutation runs, add it to `.crytic`:
```yaml
excludes:
  - src/cli.cr
```

---

## Quality chain in Crystal — what each tool answers

| Tool | Question answered | When to run |
|------|------------------|-------------|
| `crystal spec` | Does the code do what the tests say? | Every commit |
| `ameba` | Does the code respect style/lint rules? | Every commit |
| `kcov` | Which lines are executed by the specs? | On demand / weekly |
| `crytic` | Would the specs catch a real bug? | On MR (incremental) + weekly (full) |

**Coverage ≠ mutation score.** 100% line coverage with weak assertions (no `.should`) gives 0% mutation score. Always run `crystal spec` first — crytic is meaningless on a failing suite.

Typical Crystal quality pipeline order:
```
ameba → crystal spec → crytic (incremental) → kcov (optional, periodic)
```

---

## CI integration

### GitLab CI — incremental on MR

```yaml
# .gitlab-ci.yml
mutation-testing:
  stage: quality
  image: crystallang/crystal:latest
  before_script:
    - asdf install  # if using .tool-versions
    - shards install
  script:
    - |
      CHANGED=$(git diff --name-only origin/${CI_MERGE_REQUEST_TARGET_BRANCH_NAME}...HEAD \
        | grep '^src/.*\.cr$' || true)
      if [ -z "$CHANGED" ]; then
        echo "No Crystal sources changed, skipping."
        exit 0
      fi
      SUBJECTS=$(echo "$CHANGED" | sed 's/^/--subject /')
      SPECS=$(echo "$CHANGED" | sed 's|^src/||;s|\.cr$|_spec.cr|;s|^|--spec-files spec/|')
      ./bin/crytic $SUBJECTS $SPECS --threshold 75
  rules:
    - if: '$CI_PIPELINE_SOURCE == "merge_request_event"'
  allow_failure: false
```

### GitLab CI — full run weekly

```yaml
mutation-testing-full:
  stage: quality
  script:
    - shards install
    - ./bin/crytic --threshold 65
  rules:
    - if: '$CI_PIPELINE_SOURCE == "schedule"'
  allow_failure: true   # don't block main pipeline; alert separately
```

### Score threshold guidance

| Context | Recommended threshold |
|---------|----------------------|
| New code (MR) | 75–80% |
| Full project baseline | 60–70% |
| Critical business logic | 85%+ |
| Generated / boilerplate code | exclude |

Don't aim for 100% — equivalent mutants and low-value code will prevent it, and the cost of chasing the last few points rarely justifies the spec complexity it creates.

### Reporting

crytic exits non-zero when below threshold — that's enough for CI to fail.

For JSON output (useful for trend dashboards):
```bash
./bin/crytic --reporter json > mutation-report.json
```

For JUnit-compatible output (if your CI aggregates test results):
```bash
./bin/crytic --reporter junit > mutation-results.xml
```

Store the JSON report as a CI artifact to track the score trend over time.

---

## Quick reference

See `references/crytic-commands.md` for the full command and config reference.
See `references/triage-decision-tree.md` for the detailed triage guide with examples.
