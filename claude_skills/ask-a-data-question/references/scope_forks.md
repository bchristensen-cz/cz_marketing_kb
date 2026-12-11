# Scope forks: ask once, with clickable options

> Part of the `ask-a-data-question` skill. Read `../SKILL.md` first; this file is loaded on demand.
> **Read it when:** discovery is done and at least one fork is left for the user (Step 2), and
> on every item question (units default, combo eligibility, lookalike discount/promotion lines).

## Ask once

Use `AskUserQuestion`. **Every option label must carry its consequence**, drawn from the
discovery queries you just ran. "Include combos" is a bad option. "Include combos —
Ultimate Grilled Cheese is 71% combo units, so this roughly triples the number" is a
good one. The user is picking between outcomes, not between vocabulary.

Rules:

1. **One message, all forks.** Never interrogate one item at a time.
2. **Recommend a default** and mark it `(Recommended)` — put it first. Most users want
   the conventional read and just need to not be silently wrong.
3. **Show sizes.** Pull the real numbers into the option descriptions.
4. **Don't offer a fork that's locked.** Store 1111, `net_sales` definition, `person`
   filter for customer metrics — these are steward rules, not preferences. Apply them
   and note them in the assumptions line.
5. **Skip forks the user already settled.** If they gave explicit dates, don't ask dates.

## The standard fork set for item / sales questions

| Fork | Ask when | Locked answer |
|---|---|---|
| Date range | always, unless explicit | — |
| Breakdown dimension | the user named a fuzzy one ("market", "area") | — |
| Measure — units vs dollars | **don't ask — default to units** (see below) | dollars are opt-in and warned; dollars = `item_gross_sales`. `item_net_sales` is reportable on request but never reconciles to order-level net |
| Catering | always | — |
| Try 2 Combo | **only** for soups, sandwiches, salads (see below) | — |
| Which item names | whenever discovery returned >1 candidate | — |
| **Item size** | whenever a resolved item spans more than one `item_size` — **resolve it first, then fork on what you measured**; never ask when the item has one size | breakout by size is the recommended option; a combined row blends price points |
| Channel | only if the user hints at it | default: all channels |

## A filter and a breakout are two different questions — never one control

Learned the hard way 2026-07-30. A user asked to *"include catering but don't break out catering data."* The tool already did exactly that — its **Include catering** option filters and never groups. The user still had to say it, which means the control read as a breakout. That is a design failure, not a user failure.

Every attribute has two independent jobs:

| | Question it answers | Example |
|---|---|---|
| **Filter** | what gets counted | catering: exclude / include / only |
| **Breakout** | how the answer is split | catering as its own row or column |

Collapse them into one control and you get a dropdown that silently answers a question the user didn't ask. Keep them separate — in a clarifying question, in an artifact, and in your own SQL — and phrase each so its job is obvious ("this only decides what's *counted*"). The same applies to combo handling: *filter* to standalone-only is a different request from *breaking out* alone-vs-combo, and the old builder had them fused into one three-way toggle.

## When the same request comes back a third time, generalise the axis

Also 2026-07-30. The item builder was asked for market, then week-ending + store name, then more. None of those were new features — they were the same feature (group by something) unable to hold more than one value. The tell that you're patching the wrong axis: **each new request is the same verb with a different noun.** When you see that, widen the axis (make grouping a set) rather than adding another option to a fixed list. Adding the option ships faster and guarantees a fourth request.

## Answer item questions in UNITS by default — dollars are opt-in (D-009, steward rule 2026-07-30)

**Combo pricing makes per-item dollar totals misleading**, so don't reach for dollars just
because someone said "sales." Report units, and offer dollars as a follow-up with the
caveat attached.

Ultimate Grilled Cheese, 2026-05-03 → 2026-06-27, non-catering, store 1111 excluded:

| Sale shape | Units | Gross | **Per unit** |
|---|---|---|---|
| Sold alone | 24,125 | $215,890 | **$8.95** ← the menu price |
| In a combo, paid | 47,461 | $315,280 | **$6.64** ← allocated, 26% below menu |
| In a combo, free | 37,623 | $386 | **$0.01** |
| **Blended** | **109,209** | **$531,556** | **$4.87** |

A naive average price is **46% below the menu price**, and it moves with combo mix rather
than with anything anyone changed. Two items with identical menu prices will show different
"average prices" purely because one is bundled more often.

Rules:

- **Default to units.** They're unambiguous across all three shapes.
- **If the user explicitly asks for dollars or revenue**, give `item_gross_sales` and say in
  the same breath that combo components are booked at an allocated price, not the menu
  price, and that this is *gross* — order-level discounts and promotions are not allocated
  per item, so it will not tie to net sales.
- **If they want a revenue number to quote or reconcile**, that is not an item question —
  point them at order-level `net_sales` from `order_customer` and say why.
- **Never compute an "average item price"** by dividing item gross by units without stating
  the combo mix. It is the single most quotable wrong number this mart can produce.
- **If the question is the menu price** (what it costs, what it cost then, when it changed),
  it is not a sales question: answer from `claude.item_price_history` (`is_active` for today,
  `effective_from` / `effective_to` for a date, one `price_channel`). Never from `price`,
  `items.current_price` or `brinkItems`, which lag what stores ring. See
  `sales-ops-orders/references/items.md`.

The `artifacts/item-sales-builder.html` report builder enforces exactly this: units by
default, dollars behind a checkbox that surfaces the warning. **Chat answers and the tool
must agree.**

## Try 2 Combo applies to soups, sandwiches, and salads — NOT bowls (verified 2026-07-30)

`parent_rev_center_name = 'Try 2 Combo'` over 2026-05-03 → 2026-06-27, store 1111
excluded, spans these revenue centers only:

| `rev_center_name` | Lines | Distinct items |
|---|---|---|
| Combos | 863,383 | 1 |
| Sandwiches | 705,355 | 14 |
| Modifiers | 684,714 | 90 |
| Soups | 565,433 | 14 |
| Salads | 465,498 | 10 |
| Sides/Misc Items | 114,094 | 3 |
| Non Food/Bev Mis | 54,845 | 1 |
| Desserts | 10,069 | 1 |

**`Bowls` does not appear.** Confirmed at the item level: `Power Bowl` and
`Hot Honey Cottage Cheese Bowl` have **zero** `parent_rev_center_name = 'Try 2 Combo'`
lines of either shape. So for a bowl, the combo fork has one possible answer and must not
be asked. For a sandwich in the same question, it must be. **A mixed-item question needs
the fork asked once and applied only to the eligible items** — and the answer should say
which items it affected.

> **⚠️ Zero combo lines ≠ zero modifier lines** (corrected 2026-07-30). Bowls *do* appear
> as zero-priced `modifier` lines — 5,615 over that window — but all of them are
> `is_catering = true` under `parent_rev_center_name = 'Box Lunches'`. They're invisible
> under `is_catering = false`, which is precisely how the first draft of this note reached
> the wrong conclusion. Qualify every combo-slot test with
> `parent_rev_center_name = 'Try 2 Combo'`. **The general lesson is the one that matters:
> a "zero" you found while a filter was applied is not a zero.**

## Discount and promotion lines carry names that look like items — filter both out of discovery (D-009)

A discount on an item produces a line with the **item's name** in `item_name`,
`rev_center_name = 'Discount'`, `line_item_type = 'discount'`, and (since 2026-07-30)
`item_type = 'Discount'`. In the discovery query these appear as a **second candidate row
for the same product**, so the user is asked to choose between two entries that look
equally real.

**Promotion lines do the same thing as of 2026-07-31.** They now carry the *promotion's*
name — `Free Try 2 Combo`, `Free Mini Strawberry Cup`, `Free Dubai Cup` — so a search for
"try 2 combo" or "strawberry" returns a promotion as if it were a menu item, and it also
passes the standalone-sale test. All three markers read `'Promotion'` (a second build pass
that day added `rev_center_name`; earlier the same day it was NULL there). Always add:

```sql
and ifnull(ol.item_type, '') not in ('Discount','Promotion')
and ifnull(ol.rev_center_name, '') not in ('Discount','Promotion')
and ifnull(ol.line_item_type, '') not in ('discount','promotion')
```

Show `item_type` alongside `rev_center_name` in the candidate list — it's how a user tells
a real entrée row from a lookalike (steward rule 2026-07-30).

> **The reusable lesson: an upstream fix can create a downstream trap.** Naming promotions
> was strictly an improvement to the promotion data — and it moved 240K rows out of "NULL,
> invisible" into "looks like a menu item." When a build script starts populating a column
> that used to be empty, ask what *else* reads that column before calling the change safe.
