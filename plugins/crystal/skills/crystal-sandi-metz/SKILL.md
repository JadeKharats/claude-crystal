---
name: crystal-sandi-metz
description: Apply Sandi Metz's OOP rules to Crystal code — the classic 4 rules, no-else discipline, and POODR principles, all adapted to Crystal's type system. Use this skill when reviewing existing Crystal code for design violations, writing new Crystal classes or methods, refactoring a God class or a method that's grown too long, deciding how to split responsibilities, or whenever the design of a Crystal object feels off. If Crystal classes, methods, or object design are involved, this skill should be active.
---

# Crystal & Sandi Metz Rules

Sandi Metz's rules are not arbitrary size limits — they are pressure sensors. When a class hits 100 lines or a method hits 5, something is trying to become something else. The rules make that pressure visible so you can act on it.

This skill covers two modes:
- **Review mode** — analysing existing Crystal code for violations and proposing refactorings
- **Writing mode** — applying the rules proactively as new code is written

---

## The Rules

### Rule 1 — Classes ≤ 100 lines

Count only code lines (not blank lines, not comments). Includes `struct` and `module` definitions.

**Why:** A class that exceeds 100 lines almost always has more than one responsibility. The limit forces you to name that second responsibility and give it its own class.

**Crystal specifics:** Type annotations and `getter`/`setter` macros are lines. A `struct` is a value type — it's naturally smaller and should stay well below 100. A `module` used as a mixin doesn't count toward the including class's total.

**Violation:**
```crystal
class OrderProcessor  # 180 lines
  def process(order)
    validate(order)
    calculate_total(order)
    apply_discounts(order)
    charge_payment(order)
    send_confirmation(order)
    update_inventory(order)
  end
  # ...dozens more methods
end
```

**Refactoring:** Extract each concern into its own class. `OrderProcessor` becomes an orchestrator:
```crystal
class OrderProcessor
  def initialize(
    @validator : OrderValidator,
    @pricer : OrderPricer,
    @payment : PaymentGateway,
    @notifier : OrderNotifier
  )
  end

  def process(order : Order) : Result
    @validator.validate(order)
      .map { |o| @pricer.calculate(o) }
      .map { |o| @payment.charge(o) }
      .on_success { |o| @notifier.confirm(o) }
  end
end
```

---

### Rule 2 — Methods ≤ 5 lines

Count only the lines inside the method body. Type annotations on the `def` line don't count. Block contents (`.map { }`) count as one line.

**Why:** A method longer than 5 lines is likely doing more than one thing. Small methods have names — those names are documentation. Large methods hide intent behind implementation.

**Crystal specifics:** Crystal's named arguments and type system can make signatures verbose — that's fine, it's on the `def` line, not in the body.

**Violation:**
```crystal
def format_address(user : User) : String
  parts = [] of String
  parts << user.street if user.street
  if user.city && user.country
    parts << "#{user.city}, #{user.country}"
  elsif user.city
    parts << user.city
  end
  parts << user.postal_code.to_s if user.postal_code
  parts.join(", ")
end
```

**Refactoring:** Extract and name each concern:
```crystal
def format_address(user : User) : String
  [street(user), city_country(user), user.postal_code].compact.join(", ")
end

private def street(user : User) : String?
  user.street
end

private def city_country(user : User) : String?
  return user.city if user.country.nil?
  "#{user.city}, #{user.country}" if user.city
end
```

---

### Rule 3 — Methods take ≤ 4 parameters

Named arguments count. Hash/NamedTuple options count as 1. Splats (`*args`) are a smell — prefer explicit names.

**Why:** A method with 5+ parameters is doing too much, or its caller knows too much about its internals. This is a sign that parameters belong to an object.

**Crystal specifics:** Crystal's named args are natural and readable, but they don't exempt you from this rule. When 3+ parameters always travel together, they're screaming to become a struct or class.

**Violation:**
```crystal
def send_report(user_id : Int64, report_type : String, format : Symbol,
                start_date : Time, end_date : Time, include_drafts : Bool)
```

**Refactoring:** The date range and options are objects waiting to be born:
```crystal
record DateRange, from : Time, to : Time
record ReportOptions, type : String, format : Symbol, include_drafts : Bool = false

def send_report(user_id : Int64, range : DateRange, options : ReportOptions)
```

---

### Rule 4 — One object instantiated per entry point

An "entry point" is an action method in a controller (spider-gazelle/action-controller), a CLI command handler, or a job `perform` method. It should instantiate at most one domain object and delegate everything else to collaborators.

**Why:** When an entry point creates many objects, it becomes a factory — it knows too much about how things are built. That knowledge belongs to constructors and factories.

**Crystal specifics:** In spider-gazelle, action methods are the entry points. Dependency injection via constructor is the idiomatic approach.

**Violation:**
```crystal
post "/orders" do
  user    = User.find(current_user_id)
  order   = Order.new(user)
  pricer  = OrderPricer.new(TaxService.new, DiscountEngine.new)
  result  = pricer.calculate(order, params)
  render json: result
end
```

**Refactoring:**
```crystal
# Constructor injection — the action only sees OrderService
def initialize(@order_service : OrderService)
end

post "/orders" do
  render json: @order_service.create(current_user_id, params)
end
```

---

### Rule 5 — No `else`

Never use the `else` keyword. This includes `elsif` chains.

**Why:** `else` encodes the default case implicitly — it means "everything I didn't think about." As logic grows, the `else` branch silently catches unintended cases. Making every case explicit forces you to think about each one.

**Three Crystal alternatives:**

**Guard clause (early return):**
```crystal
# Before
def discount(order : Order) : Float64
  if order.premium?
    order.total * 0.2
  else
    0.0
  end
end

# After
def discount(order : Order) : Float64
  return 0.0 unless order.premium?
  order.total * 0.2
end
```

**Exhaustive `case` on union types** — Crystal's best tool:
```crystal
# Crystal enforces exhaustiveness at compile time
def label(status : OrderStatus) : String
  case status
  in .pending?   then "En attente"
  in .confirmed? then "Confirmée"
  in .shipped?   then "Expédiée"
  in .cancelled? then "Annulée"
  end
  # No else needed — and no else possible without a compiler warning
end
```

**Polymorphism** for behaviour that varies by type:
```crystal
# Instead of: if user.admin? ... else ...
module Authorizable
  abstract def can?(action : Symbol) : Bool
end

class AdminUser
  include Authorizable
  def can?(action : Symbol) : Bool = true
end

class RegularUser
  include Authorizable
  def can?(action : Symbol) : Bool
    ALLOWED_ACTIONS.includes?(action)
  end
end
```

---

## POODR Principles in Crystal

### Single Responsibility

A class should have one reason to change. Ask: "What does this class do?" — if the answer contains "and", it has two responsibilities.

The `comment` test: describe the class in one sentence. If you use "and" or "or", extract.

### Depend on abstractions (modules), not concretions

```crystal
# Tight coupling — hard to test, hard to swap
class ReportGenerator
  def generate(id : Int64)
    client = ConflueceHttpClient.new(ENV["CONFLUENCE_URL"])
    # ...
  end
end

# Loose coupling — depends on the behaviour, not the implementation
module WikiClient
  abstract def publish(title : String, content : String) : Bool
end

class ReportGenerator
  def initialize(@wiki : WikiClient)
  end
end
```

### Composition > Inheritance

Prefer `include Module` over `< ParentClass`. Inheritance answers "is-a" — use it only when that relationship is true for the entire lifetime of the object. Composition answers "has-a" or "does-a".

```crystal
# Inheritance for true is-a
class AdminUser < User; end  # AdminUser IS a User

# Composition for behaviour
module Auditable
  def audit_log(action : String)
    AuditLog.record(self.class.name, action)
  end
end

class Order
  include Auditable  # Order is not an Auditable, it HAS auditing behaviour
end
```

### Law of Demeter — one dot

A method should only call methods on: `self`, its arguments, objects it creates, or its direct collaborators. Never chain beyond one level.

```crystal
# Violation: train wreck
user.account.subscription.plan.price

# Compliant: delegate
class User
  def subscription_price : Money
    @account.subscription_price
  end
end
```

### Tell, Don't Ask

Don't query an object's state to decide what to do — tell it what you want.

```crystal
# Asking (bad)
if order.status == :pending
  order.status = :confirmed
  order.confirmed_at = Time.utc
end

# Telling (good)
order.confirm
```

---

## Review mode — How to analyse Crystal code

When reviewing a Crystal file, go through each rule in order:

1. **Count lines** in each class/struct/module. Flag anything over 100.
2. **Count lines** in each method body. Flag anything over 5.
3. **Count parameters** of each method. Flag anything over 4.
4. **Scan entry points** for multiple `new` calls.
5. **Grep for `else`/`elsif`**. For each one, identify the right alternative.
6. **Check `def` signatures** — are they calling into collaborators' collaborators? (Law of Demeter)

For each violation, report:
- Location (file:line)
- Which rule is violated
- One concrete refactoring suggestion with Crystal code

Prioritise violations that indicate a missing class (Rule 1 + Rule 3 together) — these are the highest-value refactors.

---

## Writing mode — Applying rules proactively

When writing new Crystal code:

- **Start with the interface** (a `module` with `abstract def`) before the implementation. This forces you to think about what the class does before how it does it.
- **Stop at 5 lines.** If a method reaches 5 lines, pause and extract before continuing.
- **Name the thing before you build it.** If you can't name an extracted method or class, you don't understand the responsibility yet.
- **Inject dependencies via constructor.** Anything that could change or be faked in tests is a dependency.
- **When you reach for `else`, stop.** Ask: is this a guard clause? A missing type? A missing class?

---

## Quick reference

| Rule | Limit | Crystal signal to extract |
|------|-------|--------------------------|
| Class length | 100 lines | `# and also...` in the description |
| Method length | 5 lines | Second verb in the method name |
| Parameters | 4 | 3+ params always travel together |
| Entry point | 1 `new` | Multiple `ClassName.new` in same method |
| No else | 0 `else` | `case/in` on enum, guard clause, or new class |
