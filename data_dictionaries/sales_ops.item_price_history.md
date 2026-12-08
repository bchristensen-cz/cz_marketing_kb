# Data Dictionary: `marketing-data-442316.sales_ops.item_price_history`

**One row per price an item held at a store in a price channel, with the dates it held it.** Built from the
price actually rung on each sale line (`brink.brinkOrderItem.Price`), because `brink.brinkItems` only carries
today's price and is not always current (see the gotchas).

- **Build:** [`sql/sales_ops.item_price_history.sql`](../sql/sales_ops.item_price_history.sql). Scheduled query
  `sales_ops item_price_history (weekly)`, config `6b230d83-0000-2a0f-8214-14223bb4d56e`, `every monday 14:00` UTC
  (07:00 MST / 08:00 MDT). Full-history rebuild every run (`create or replace`), ~7 GB. Deployed 2026-12-02.
- **Grain:** (`item_id`, `store_id`, `price_channel`, `price_seq`). Clustered on `item_id`, `store_id`.
- **Coverage:** complete Mon-Sun weeks from 2018-08-13 to the Sunday before the run. Stores 1111 and 999 excluded; store 9999 (no `store_info` row, 22 rows, NULL `store_name`) is present.
- **Size at first build (2026-12-02):** 271,335 rows, 102,047 current, 12,999 active (table rebuilt by a manual job 2026-12-03 09:07 MT with `is_active` and the `IsCleared` filter; row count unchanged), 169,288 price changes, 1,118 items, 96 stores. Audited 2026-12-03: 0 FAIL, 119 re-derived rows matched on every field.
- **Scheduled config verified 2026-12-08.** The config text equalled this repo script (with `is_active` and the
  `IsCleared` filter), and the first Monday run fired 2026-12-07 14:00 UTC: 272,126 rows, 17,095 active. The hourly
  order marts read this table for the Try 2 regular-price weights.
- **The same script builds a second table** since 2026-12-08: [`sales_ops.try2_component_price`](sales_ops.try2_component_price.md)
  (what an entrée is worth inside a Try 2). Config text updated through the Data Transfer API and verified equal to
  the repo file the same day; `bq update --params` fails on Windows because the script exceeds the 8,191-character
  command line.
- **Exposed to standard users** as the pass-through view [`claude.item_price_history`](claude.item_price_history.md) (2026-12-03).

## The rule

1. **Lines in scope:** `brinkOrderItem` lines not voided, deleted or cleared (same filter as the order marts), not a combo component
   (`CompositeOrderItemId is null`: components ring `$0` and carry the combo's value), `Price > 0`, and not a
   fee / tip (name regex `\b(fee|tip)\b`), gift card or ask-price (open price) item.
2. **Weekly dominant price:** for each item x store x price channel x week (week ending Sunday), a week
   **qualifies** when it has **at least 5 priced lines** and **one price holds at least 70% of them**. That price
   is the week's price. (Steward threshold 2026-12-02; both values are `declare`s at the top of the script and
   are stamped on every row as `share_threshold` / `min_lines`.)
3. **New row** when a qualifying week's price differs from the previous qualifying week's price. Weeks that do
   not qualify (a mid-week change, a few overrides, too few sales) never open or close a row.
4. **Dates:** `effective_from` = first business date the new price was rung, looking back to the previous price's
   last qualifying week (so a Thursday change dates to Thursday). `effective_to` = the day before the next row's
   `effective_from`; NULL on the current row. Ranges are contiguous with no overlaps within a cell.

## Columns

| Column | Type | Notes |
|---|---|---|
| `item_id` | INTEGER | Brink item id. Joins `order_lines.item_id` and `sales_ops.items` |
| `item_name`, `item_size` | STRING | Today's values from `sales_ops.items` (not historical) |
| `store_id`, `store_name` | INTEGER / STRING | `store_name` from `sales_ops.store_info`; NULL for one store (22 rows, 2026-12-04) |
| `price_channel` | STRING | `In-Store`, `Digital`, `Catering`, `Fundraiser`, or the aggregator for third party: `DoorDash`, `UberEats`, `GrubHub`, `Postmates`, `Google`. Store 50 (food truck) lands in `Catering` under the finance rule. Derived from `order_customer.revenue_category`, with `Third_Party` split by `destination` (each aggregator has its own markup) and pre-2023 `Other` folded into `In-Store` |
| `price_seq` | INTEGER | 1 = first price seen for the cell, then +1 per change |
| `price` | FLOAT | Unit list price rung, rounded to cents, before modifiers and discounts |
| `prior_price`, `price_change`, `price_change_pct` | FLOAT | vs the previous row; NULL on `price_seq = 1` |
| `effective_from`, `effective_to` | DATE | See the rule |
| `is_current` | BOOLEAN | Latest row for the cell. **Not "selling now"**: 89,048 of 102,047 current rows did not qualify in the last complete week and 56,225 last qualified before 2025 (e.g. a Fountain Beverage id unsold since Jan 2023). For a price list use `is_active` |
| `is_active` | BOOLEAN | `last_qualified_week_ending` = the last complete week before the run: the price in effect now |
| `first_qualified_week_ending`, `last_qualified_week_ending` | DATE | Sundays |
| `qualified_weeks` | INTEGER | Qualifying weeks in the run |
| `lines_at_price` | INTEGER | Lines at this price summed over the qualifying weeks |
| `price_share` | FLOAT | `lines_at_price` / all priced lines in those weeks |
| `share_threshold`, `min_lines` | FLOAT / INTEGER | Rule parameters the row was built with |
| `built_at` | TIMESTAMP | Run time |

## Gotchas

- **`brinkItems.Price` lags reality.** Of 7,002 current In-Store rows sold in the week ending 2026-11-29, 3,226
  match `brinkItems.Price` and 3,763 are *above* it (none below). Example: Fountain Bev (Regular) rings $3.19 at
  100% share since Jan/Feb 2026 at stores 131/162/... while `brinkItems` still says $2.99. Use this table, not the
  master, for "what did it cost". Note `order_lines.qty` divides by the master price, so it inherits the lag.
- **Third-party prices really do round-trip.** DoorDash 2024 shows 3,564 A -> B -> A moves averaging 1.6%; the B price
  lasted ~10 calendar weeks (6.3 qualifying weeks). Almost all come from chain-wide DoorDash menu changes on 2024-01-23,
  2024-03-28 and 2024-05-06 (audit 2026-12-03). In-Store and Digital have ~0.05% round trips.
- **History is rebuilt every week.** Rows are deterministic, so old rows come back unchanged unless Brink rewrites
  old sale lines. A row's `price_seq` can shift if that happens; key on `effective_from` for anything durable.
- **Combo pricing is not here.** Try 2 / Kids Combo components ring `$0` and are excluded; the combo header
  (e.g. digital `642361973`) is included at its own price.
