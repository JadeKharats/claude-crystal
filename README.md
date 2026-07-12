# claude-crystal

Claude Code skills for the [Crystal](https://crystal-lang.org) programming language —
written by a Crystal ambassador who uses them daily.

Coverage tells you which lines ran. These skills care about whether your code is
**well-designed, well-tested, and whether your tests would actually catch a bug**.

## What's inside

| Skill | What it does |
|-------|--------------|
| `crystal-tdd` | Drives the Red-Green-Refactor cycle in Crystal: spec structure, matchers, test doubles, spec_helper conventions, debugging specs that pass when they shouldn't. |
| `crystal-mutation-testing` | Runs and triages mutation testing with [crytic](https://github.com/hanneskaeufler/crytic): dev-loop incremental runs, CI quality gates, full-project baselines, and a decision tree for surviving mutants. |
| `crystal-sandi-metz` | Applies Sandi Metz's rules (100-line classes, 5-line methods, no-else discipline, POODR principles) adapted to Crystal's type system — in review mode and in writing mode. |
| `crystal-sql` | Builds SQL in Crystal with [crystal-db](https://github.com/crystal-lang/crystal-db) following [Kagi's production practices](https://hackmd.io/@z64/HyO9TvYTj): raw SQL in heredocs, feature-oriented query functions on a `DB` module, one `DB::Serializable` + `NonStrict` struct per query, enum converters, transaction composition, and schema migrations with [micrate](https://github.com/amberframework/micrate). |
| `crystal-api-init` | Scaffolds a Crystal HTTP API on [action-controller](https://github.com/spider-gazelle/action-controller) `~> 8.0` from the [spider-gazelle template](https://github.com/spider-gazelle/spider-gazelle) (bundled in the skill): built-in CLI, annotation routing with typed params, controller specs, OpenAPI generation, `FROM scratch` container image. |

## Install

In Claude Code:

```
/plugin marketplace add JadeKharats/claude-crystal
/plugin install crystal@claude-crystal
```

That's it. The skills activate automatically whenever Crystal code, specs, or design
questions are in play.

## Why skills instead of a long CLAUDE.md?

Skills load on demand: Claude reads the two-line description of each one, and pulls in
the full instructions only when the task matches. Your context stays lean, and the
guidance is versioned, shareable, and testable (see `evals/` in crystal-sandi-metz).

## Example: killing mutants

Without the skill, "add tests" tends to produce specs that chase coverage. With
`crystal-mutation-testing` active, asking

> mes specs sont vertes mais je ne leur fais pas confiance — aide-moi

gets you: an incremental crytic run on the changed files, a triage of surviving
mutants (real gap vs. equivalent mutant), and the missing assertions — not just more
executed lines.

## License

MIT — see [LICENSE](LICENSE).
