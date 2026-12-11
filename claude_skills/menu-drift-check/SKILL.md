---
name: menu-drift-check
description: Weekly steward check for menu and item-structure changes (new ids, renames, category or item_type moves, price and line-type shifts, name splits) that silently break item growth rates. Run by the "Weekly menu drift check" scheduled task; usable by hand any time a growth number looks wrong.
---

# Menu drift check (steward routine)

> **Freshness:** written 2026-09-24 from the Kids Combo restructure. Re-measure the thresholds
> if the catalogue changes shape (they are tuned to ~90 stores and 500-600 selling ids).

Detects menu and item-structure changes (new ids, renames, category or `item_type` moves, price and
line-type shifts, name splits) that leave the data accurate but silently break item growth rates.
Why it exists (the 2026-06-01 Kids Combo restructure): [`references/background_and_reading.md`](references/background_and_reading.md).

## Steps
1. **Run the check.** [`sql/checks/menu_drift_weekly.sql`](../../sql/checks/menu_drift_weekly.sql), eight blocks, each a
   standalone statement. Run them **one at a time, in order**. Block 1 writes; 2-8 are read-only.
   Everything reads `sales_ops.items`, `sales_ops.item_daily` and `sales_ops.items_snapshot` only.
   Total cost is a few hundred MB. **Never widen it to `order_lines`** to get a finer answer; the
   weekly window on `item_daily` is the whole point.
2. **Know the window and blocks.** Window: **wk** = last complete Mon-Sun week (`date_sub(last_day(current_date('America/Denver'),
   week(monday)), interval 7 day)` is its Sunday `week_ending`); **base** = the four weeks before it.
   Blocks: 1 writes the weekly `items` snapshot; 2 renames / resizes / category, type, price and
   digital-menu changes, new / gone ids vs the previous snapshot; 3 new ids with real volume;
   4 volume surges and collapses per id; 5 price or line-type shift on an existing id; 6 a name whose
   set of ids / item_types / rev_centers changed; 7 one id under two names or sizes; 8 category
   totals (context, not alarms). Thresholds and the Kids Combo backtest per block are in
   [`references/background_and_reading.md`](references/background_and_reading.md).
3. **Read the run.** Read [`references/background_and_reading.md`](references/background_and_reading.md)
   ("How to read a run") on every run before writing anything, and
   [`references/standing_findings_2026-09-24.md`](references/standing_findings_2026-09-24.md) whenever a
   row touches Kids Combo, kids entrees, Try 2 Combo ids, or block 6 shows one name on several ids.
4. **Log each event (not each row).** **Asana task** on the Claude Data board (project `1216769551099591`), titled
   `Menu drift: <item or family> - <one-line what changed> (wk ending <date>)`. Body: the rows from
   each block that describe it, the affected canonical columns (`item_type`, `item_name`,
   `rev_center_name`, `line_item_type`), which KB rules or dictionaries need a sentence, and the
   proposed build change if one is obvious. Search the board first (`Menu drift:` + the item id) and
   add a comment instead of a duplicate when the event is already logged.
5. **Send the Monday summary.** The Monday summary to the steward lists events, not rows: item, what changed, which reports are
   now wrong and in which direction, the Asana link. One line each. "No structural change" is a
   valid and common result.

## Running it by hand
Any time an item growth rate looks implausible, run blocks 3-6 with `p.wk_end` pinned to the
first week the number moved (replace the `date_sub(last_day(...))` expression with
`date '<sunday>'`). If a row for that item appears, the growth rate is measuring a structure
change; say so before anyone acts on it.

## Checklist
- [ ] Blocks run one at a time, in order; only block 1 writes.
- [ ] Never widen the check to `order_lines`.
- [ ] Rows grouped into events before writing anything (blocks 3, 4, 5, 6 often describe one event).
- [ ] LTO launch (new id with a real price, no partner id collapsing, no line-type shift) = "LTO launch, no action".
- [ ] Restructure = new `$0` / `Composite` id (3) + sibling collapsing (4) + components crossing zero or flipping line type (5) + name split (6), category flat (8).
- [ ] Block 8 verdict: category flat and items moved = restructure, not a sales change; every item-level number in that category needs an id-aware rewrite.
- [ ] Block 2 rows are always structural: history was rewritten at the last 5am reload, so saved queries on the old value now return a different number.
- [ ] Block 7 is informational unless a high-volume id is new to it.
- [ ] One name on several ids: break the ids out by `order_customer.destination` before calling either one old or new.
- [ ] One Asana task per event, board searched first; comment instead of duplicating.
- [ ] **Do not edit the build scripts or the KB from the scheduled run.** The steward decides. The run reports and logs.
