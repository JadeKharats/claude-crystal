---
name: crystal-tdd
description: Apply TDD (Red-Green-Refactor) in Crystal projects. Use this skill whenever Crystal code is being written or tested — new classes, new methods, new features, adding specs to existing code, structuring spec files, choosing matchers, setting up test doubles, or debugging a spec that passes when it shouldn't. If Crystal code is involved and tests are part of the picture, this skill should be active.
---

# Crystal TDD Skill

This skill guides you through Test-Driven Development in Crystal — from writing the first failing spec to a clean, refactored implementation.

## The Cycle

```
Red  → Write a failing spec that defines the desired behaviour
Green → Write the minimal code to make it pass (no more, no less)
Refactor → Improve the code without changing observable behaviour
```

Before moving from Red to Green, always read the failure message. It must fail for the right reason — a wrong error message means the test doesn't actually test what you think.

---

## Spec file conventions

Mirror `src/` with `spec/`:

```
src/payment/calculator.cr   →   spec/payment/calculator_spec.cr
src/user.cr                 →   spec/user_spec.cr
```

### `spec_helper.cr` — le point d'entrée central

La plupart des projets Crystal utilisent un fichier `spec/spec_helper.cr` qui centralise les requires et les helpers partagés :

```crystal
# spec/spec_helper.cr
require "spec"
require "../src/**"

# helpers custom, matchers partagés, etc.
```

Chaque spec file fait ensuite simplement :

```crystal
require "./spec_helper"
```

Note : `require "spec"` est auto-chargé par `crystal spec`, donc l'inclure explicitement dans `spec_helper.cr` est facultatif — mais ça documente l'intention et ne pose aucun problème.

Pour un seul fichier isolé sans `spec_helper.cr` :

```crystal
require "../src/payment/calculator"
```

---

## Structure: describe / context / it

```crystal
require "spec"
require "../src/order"

describe Order do
  describe "#total" do
    context "with no items" do
      it "returns zero" do
        order = Order.new
        order.total.should eq 0
      end
    end

    context "with items" do
      it "sums item prices" do
        order = Order.new
        order.add_item(price: 10)
        order.add_item(price: 25)
        order.total.should eq 35
      end
    end
  end

  describe "#empty?" do
    it "returns true when no items" do
      Order.new.empty?.should be_true
    end
  end
end
```

**Rules:**
- `describe` for a class or method name (`"#instance_method"`, `".class_method"`)
- `context` for a condition or state (`"when user is admin"`, `"with empty list"`)
- `it` for a single observable behaviour — one logical assertion per `it` block

---

## Core matchers

```crystal
# Equality
value.should eq 42
value.should_not eq 0

# Truthiness
value.should be_true
value.should be_false
value.should be_nil
value.should_not be_nil

# Type
value.should be_a(String)

# Numeric proximity
value.should be_close(3.14, 0.001)

# Collections
array.should contain(item)
array.should be_empty
array.size.should eq 3

# Strings
string.should match /pattern/
string.should start_with "prefix"
string.should end_with "suffix"

# Exceptions
expect_raises(ArgumentError) { risky_call }
expect_raises(ArgumentError, "message") { risky_call }
```

---

## Setup and teardown

```crystal
describe Cache do
  before_each do
    # runs before each `it` block — prefer this over before_all
    @cache = Cache.new
  end

  after_each do
    @cache.clear
  end

  # before_all / after_all: run once for the whole describe block.
  # Use only for expensive shared state (DB connection, server start).
  # Avoid when tests mutate the shared state.
end
```

Use instance variables (`@var`) to share state between `before_each` and `it` blocks in the same `describe`.

---

## Test doubles

Crystal has no built-in mock library. Two practical approaches:

### 1. Manual double (recommended for simple cases)

Define a struct or class that implements the same interface:

```crystal
# Interface (module, plus idiomatique que abstract class — ne consomme pas l'héritage)
module Notifier
  abstract def send(message : String) : Bool
end

# Double for specs
class FakeNotifier
  include Notifier
  getter sent_messages = [] of String

  def send(message : String) : Bool
    @sent_messages << message
    true
  end
end

# In spec
it "notifies on checkout" do
  notifier = FakeNotifier.new
  cart = Cart.new(notifier: notifier)
  cart.checkout

  notifier.sent_messages.should contain("Order confirmed")
end
```

### 2. Spectator shard (for richer doubles)

Add to `shard.yml`:
```yaml
dependencies:
  spectator:
    github: icy-arctic-fox/spectator
```

```crystal
require "spectator"

Spectator.describe Cart do
  let(notifier) { double("notifier") }
  let(cart) { Cart.new(notifier: notifier) }

  before_each do
    allow(notifier).to receive(:send).and_return(true)
  end

  it "notifies on checkout" do
    cart.checkout
    expect(notifier).to have_received(:send).with("Order confirmed")
  end
end
```

Prefer manual doubles unless you need argument matchers or call count verification — manual doubles are explicit, compile-time safe, and require no extra dependency.

---

## Running specs

```bash
crystal spec                                 # all specs
crystal spec spec/order_spec.cr              # single file
crystal spec spec/order_spec.cr:42           # specific line
crystal spec --verbose                       # show all test names
crystal spec --fail-fast                     # stop on first failure
crystal spec --order random                  # shuffle order (find coupling)
```

---

## TDD workflow in practice

### Step 1 — Write the failing spec

Start with the simplest behaviour:

```crystal
it "calculates VAT at 20%" do
  calculator = VatCalculator.new
  calculator.apply(amount: 100).should eq 120
end
```

Run it. The compiler will error: `Error: undefined constant VatCalculator`. That's the right failure.

### Step 2 — Write minimal implementation

```crystal
class VatCalculator
  def apply(amount : Int32) : Int32
    amount * 120 // 100
  end
end
```

Run it. Green.

### Step 3 — Refactor

Extract constants, rename for clarity, remove duplication — but keep specs green throughout.

```crystal
class VatCalculator
  VAT_RATE = 0.20

  def apply(amount : Number) : Float64
    amount * (1 + VAT_RATE)
  end
end
```

Run specs again to confirm.

### Step 4 — Triangulate with a second example

Add another `it` to drive out edge cases:

```crystal
it "applies zero VAT to exempt items" do
  calculator = VatCalculator.new
  calculator.apply(amount: 100, exempt: true).should eq 100
end
```

Red → Green → Refactor again.

---

## What makes a good spec

**One reason to fail.** Each `it` tests one behaviour. If the test can fail for two different reasons, split it.

**Arrange-Act-Assert.** Three clear parts, no interleaving:

```crystal
it "adds item to cart" do
  # Arrange
  cart = Cart.new
  item = Item.new(name: "Book", price: 15)

  # Act
  cart.add(item)

  # Assert
  cart.items.should contain(item)
end
```

**Descriptive names.** The `it` string should read as a sentence: `"it returns zero when empty"`, not `"it works"`.

**`pending` pour les specs non encore implémentées.** Deux syntaxes :

```crystal
pending "handles negative amounts"          # spec vide, signalée en jaune

it "handles concurrent access" do
  pending "needs thread-safe implementation"  # échec explicite avec message
  # ... assertions jamais atteintes
end
```

**No logic in tests.** No `if`, no loops, no string interpolation to build expected values. Conditional logic in a test means you're testing two things.

**Test behaviour, not implementation.** Don't assert on private methods or internal state. If you need to, the design is pushing back — listen to it.

---

## Red flags to watch for

| Signal | What it means |
|--------|--------------|
| Spec passes without any implementation | Test doesn't actually test anything |
| Spec always passes regardless of change | Missing assertion or wrong object |
| Test is hard to arrange | Too many dependencies — consider extracting |
| Many `before_all` with shared mutable state | Tests are coupled — use `before_each` |
| Testing private methods | Break out a new class |
| Spec file is longer than the implementation | Over-testing internals |

---

## Integration with mutation testing

After a TDD cycle on critical code, run [crytic](https://github.com/hanneskaeufler/crytic) to verify your specs actually kill mutants:

```bash
crytic --spec-files spec/order_spec.cr
```

Surviving mutants reveal gaps: add targeted `it` blocks to kill them. See the `crystal-mutation-testing` skill for a full workflow.

---

## Checklist before committing

- [ ] `crystal spec` — all green
- [ ] New code has at least one spec per public method
- [ ] Each spec has a single, clear assertion
- [ ] No `pending` or `skip` left without a comment explaining why
- [ ] `crystal tool format spec/` — specs are formatted
