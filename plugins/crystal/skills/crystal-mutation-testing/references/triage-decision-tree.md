# Triage des mutants survivants — Arbre de décision

## Arbre complet

```
Mutant survived
│
├─ 1. Le code muté compile-t-il et est-il atteignable ?
│   │
│   ├─ NON (dead code, branche jamais empruntée)
│   │   → Mutant non pertinent
│   │   → Option A : supprimer le dead code
│   │   → Option B : # crytic:disable + commentaire pourquoi
│   │
│   └─ OUI
│       │
├─ 2. La mutation change-t-elle le comportement observable ?
│   │
│   ├─ NON → Mutant équivalent
│   │   Exemples :
│   │     - `x + 0` muté en `x + 1` dans un bloc jamais retourné
│   │     - Changement d'un message de log (comportement non observable)
│   │     - Inversion d'un booléen dans une branche if/else symétrique
│   │   → # crytic:disable avec explication
│   │   → Ne pas écrire un test pour forcer la mort du mutant équivalent
│   │
│   └─ OUI — la mutation change quelque chose qui compte
│       │
├─ 3. Existe-t-il déjà un spec qui DEVRAIT attraper ça ?
│   │
│   ├─ OUI → Assertion manquante dans un spec existant
│   │   Exemples :
│   │     - Spec appelle la méthode mais n'assert pas la valeur retournée
│   │     - Spec vérifie qu'une exception est levée mais pas le message
│   │     - Spec vérifie la structure mais pas une valeur précise
│   │   → Ajouter .should eq / .should be_false / expect_raises(Err, msg)
│   │   → Triangulation : ajouter un deuxième exemple qui distingue les cas
│   │
│   └─ NON → Comportement non couvert du tout
│       │
├─ 4. Ce comportement vaut-il la peine d'être spécifié ?
│       │
│       ├─ OUI → Spec manquant → écrire un nouveau `it`
│       │   Priorité haute si :
│       │     - Logique métier (calcul de prix, règle de validation)
│       │     - Branche conditionnelle principale
│       │     - Valeur de retour critique
│       │
│       └─ NON → Mutant de faible valeur
│           Exemples :
│             - Wording d'un message d'erreur interne
│             - Constante de timeout (5s vs 6s ne change pas le contrat)
│             - Détail d'implémentation sans impact externe
│           → # crytic:disable + commentaire
│           → Ou ajouter à excludes dans .crytic si récurrent
```

---

## Catégories de mutants avec exemples Crystal

### 1. Assertion manquante (le plus courant)

**Mutant :**
```crystal
# Original
def discount(order : Order) : Float64
  return 0.0 unless order.premium?
  order.total * 0.2    # ← BoolLiteralFlip: premium? → !premium?
end
```

**Spec actuel (insuffisant) :**
```crystal
it "applies discount" do
  order = Order.new(total: 100.0, premium: true)
  calculator.discount(order)  # appelé mais valeur non assertée !
end
```

**Fix :**
```crystal
it "applies 20% discount to premium orders" do
  order = Order.new(total: 100.0, premium: true)
  calculator.discount(order).should eq 20.0
end

it "applies no discount to non-premium orders" do
  order = Order.new(total: 100.0, premium: false)
  calculator.discount(order).should eq 0.0
end
```

---

### 2. Mutant équivalent

**Mutant :**
```crystal
# Original
def format_log(event : Symbol) : String
  "event=#{event} ts=#{Time.utc}"
end
# crytic mute "event=" en "xvent=" → survit car aucun spec ne vérifie le log
```

**Analyse :** Ce format de log est interne, non exposé dans les contrats. Le tester en dur crée du couplage inutile.

**Fix :** `# crytic:disable` — le comportement n'est pas observable depuis l'extérieur.

---

### 3. Spec manquant — branche conditionnelle

**Mutant :**
```crystal
# Original
def apply_late_fee(invoice : Invoice) : Money
  return Money.zero unless invoice.overdue?  # ← flip: overdue? → !overdue?
  invoice.amount * 0.05
end
```

**Spec actuel :**
```crystal
it "applies late fee" do
  invoice = Invoice.new(amount: 200, overdue: true)
  apply_late_fee(invoice).should eq Money.new(10)
end
# La branche `unless overdue?` n'est jamais testée
```

**Fix — triangulation :**
```crystal
it "returns zero for non-overdue invoices" do
  invoice = Invoice.new(amount: 200, overdue: false)
  apply_late_fee(invoice).should eq Money.zero
end
```

---

### 4. Mutant de faible valeur — constante de configuration

**Mutant :**
```crystal
RETRY_LIMIT = 3  # IntLiteralChange: 3 → 4
```

**Analyse :** La valeur exacte de la constante est une décision de configuration, pas un invariant métier à asserter. Un test de `RETRY_LIMIT == 3` serait un test de valeur arbitraire.

**Fix :** Exclure la ligne ou le fichier de config dans `.crytic`.

---

## Règles de triage — résumé

| Diagnostic | Action |
|-----------|--------|
| Assertion manquante | Ajouter `.should` dans le spec existant |
| Spec manquant | Écrire un nouveau `it` (triangulation) |
| Mutant équivalent | `# crytic:disable` + commentaire |
| Dead code | Supprimer le code mort |
| Faible valeur (config, log) | `# crytic:disable` ou exclure le fichier |

## Quand s'arrêter

Un score de **75–85% est excellent** pour du code métier. Les mutants restants au-delà sont presque toujours soit équivalents, soit de faible valeur. Chasser les derniers 15% génère des specs fragiles et surchargés qui cassent au moindre refactoring.

Exception : **logique critique** (calculs financiers, règles de sécurité, validation de données entrantes) → viser 90%+.
