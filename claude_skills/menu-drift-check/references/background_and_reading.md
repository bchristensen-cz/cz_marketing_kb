# Background and how to read a run

> Part of the `menu-drift-check` skill. Read `../SKILL.md` first. **Read it when:** you are interpreting a run (step 3 of the skill), or you need the Kids Combo history that set the thresholds.
> Moved verbatim from `SKILL.md` on 2026-12-11 (steps + checklist restructure).

## Why this exists

On 2026-06-01 the POS Kids Combo was restructured in Brink: a new `Composite` id **643647054**
(`item_name_raw = 'Kids Combo '`, trailing space, `$0.00`) took the POS half of Kids Combo volume
(digital and third-party orders stayed on 642361971, which is still live),
the price moved onto the kids entree lines (Grilled Cheese Sandwich / Chicken Tenders / Fruit Cup /
Soup went from `$0` modifiers to `$3.39` items), and because the build rule is
`bi.name = 'Kids Combo'` with no `trim()`, the new id landed in `item_type = 'Entree'` while the
old id 642361971 stayed `'Kids Meals'`.

Nothing broke and nothing was NULL, so no existing check fired. Sixteen weeks later:

| What a report measured | What it read | Reality |
|---|---|---|
| `item_type = 'Kids Meals'` units | **-55%** | flat: only the old id is in that bucket |
| `item_name = 'Kids Combo'` gross | **-50%** | flat: the new id carries $0 |
| Kids Grilled Cheese as `line_item_type = 'item'` | **+8,700%** | the same sandwiches, now priced lines |
| `rev_center_name = 'Kids Meals'` gross | -0.1% | this was the one true number |

Every one of those is a legitimate query against documented columns. The data was accurate; the
**structure** changed under the query. That class of change needs its own detector.

## Block reference with thresholds and the Kids Combo backtest

| Block | Catches | Threshold | Kids Combo backtest |
|---|---|---|---|
| 1 | (writes the weekly snapshot of `items`) | | |
| 2 | renames, resizes, `rev_center` / `item_type` moves, reprices, digital-menu toggles, new / gone ids | any change vs previous snapshot | n/a (first snapshot 2026-09-24) |
| 3 | new ids with real volume | `first_sold_date` within 35 days and (>= 250 units or >= 10 stores in wk) | 643647054: 5,751 units / 87 stores in week 1 |
| 4 | volume breaks per id | surge >= +100% at >= 1,000 units; collapse <= -30% on a >= 2,000/wk baseline | old id -33.7%, new id surge, both in week 1 |
| 5 | price or line-type shift on an existing id | avg unit price moves >= 15% and >= $0.25, or crosses zero, or `item` line share moves >= 15 pts; >= 500 units both windows | all four kids entrees `$0.03 -> $1.23`, kids drinks `line_type_shift` |
| 6 | a name whose set of selling ids / item_types / rev_centers changed, or spans two `item_type`s | count change vs base, or `item_types_wk > 1` | fired week ending 2026-05-10, the pilot week, four weeks before launch |
| 7 | one id under two names or sizes across stores | any `name_variants > 1` day | steady-state list of the store-scoped Brink defect |
| 8 | category totals (context, not alarms) | none | Kids Meals gross flat while every item moved |

Block 8 is the verdict line: **if the category is flat and the items moved, it is a restructure,
not a sales change**, and every item-level number in that category needs an id-aware rewrite.

## How to read a run

1. Blocks 3, 4, 5 and 6 together describe one event when the same ids or names appear in several.
   Group them by event before writing anything. LTO launches show up in 3 and 4 every few weeks
   and are **expected**: a new id with a real price, no partner id collapsing, no line-type shift.
   Say "LTO launch, no action" and move on.
2. A restructure looks like: a new `$0` or `Composite` id (3) **plus** a sibling with the same
   `item_name` collapsing (4) **plus** components whose price crossed zero or whose line type
   flipped (5) **plus** a name-split row (6), with the category flat (8).
3. Block 2 rows are always structural. A `renamed` / `category_moved` / `type_moved` row means
   history was rewritten at the last 5am reload: any saved query that filters on the old value now
   returns a different number than it did last week.
4. Block 7 is informational unless a high-volume id is new to it.

