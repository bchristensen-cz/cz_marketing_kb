# Data Dictionary: `marketing-data-442316.sales_ops.try2_component_price`

**What a Try 2 Combo entrée is worth inside the combo, beside the same item sold alone.** One row
per week x `item_id` x `price_channel`, chain-wide. Exposed to standard users as the pass-through
view `claude.try2_component_price` ([`sql/claude.try2_component_price.sql`](../sql/claude.try2_component_price.sql)).

- **Grain:** (`week_ending`, `item_id`, `price_channel`), unique. 50,452 rows, 76 item ids,
  weeks ending 2023-01-08 to 2026-12-06 (built 2026-12-08).
- **Build:** second statement of [`sql/sales_ops.item_price_history.sql`](../sql/sales_ops.item_price_history.sql),
  scheduled query `sales_ops item_price_history (weekly)`, `every monday 14:00` UTC (07:00 MST /
  08:00 MDT). Full rebuild, about 9 GB a run for both statements. Runs after `item_price_history`,
  which it reads for `combo_price`.
- **Built:** 2026-12-08 (steward request).

## Why it exists

Brink rings every Try 2 component at **$0** (0 of ~600K in-store component lines priced,
2026-11-09 to 12-06), so `item_price_history` has no in-combo price. The value only exists as the
`order_marts` `try2_alloc` split: the combo price is pooled, a premium upcharge stays on its entrée,
and the rest is split over the entrées by regular price (from `item_price_history` on the order
date). That lands on `order_lines.item_gross_sales`. This table aggregates it weekly.

**It is a distribution, not a price.** The same sandwich is worth more beside a cheap soup than
beside a premium salad. Quote the average with the p10 / p90 spread.

## Columns

| Column | Type | Notes |
|---|---|---|
| `week_ending` | DATE | Sunday (house week). Complete weeks only |
| `item_id` | INTEGER | Entrée id (`rev_center_name` in Salads / Sandwiches / Soups / Bowls) |
| `item_name`, `item_size`, `rev_center_name` | STRING | From `sales_ops.items` |
| `price_channel` | STRING | Same rule as `item_price_history`: `revenue_category`, Third_Party split by aggregator, `Other` folded into `In-Store` |
| `combo_price` | FLOAT | Most common Try 2 Combo price across store rows covering that week in that channel (any `item_name = 'Try 2 Combo'` id). $13.29 In-Store / Digital, $16.61 DoorDash / UberEats / GrubHub, $15.29 Postmates on 2026-12-06 |
| `try2_units` | FLOAT | Units inside a Try 2 (`parent_rev_center_name = 'Try 2 Combo'`, `item` or `modifier` lines: digital sends entrées as modifiers) |
| `try2_avg_value` | FLOAT | Allocated gross ÷ units |
| `try2_p10_value`, `try2_median_value`, `try2_p90_value` | FLOAT | Per-line value deciles (approximate). The spread is the partner effect |
| `standalone_units`, `standalone_avg_price` | FLOAT | Same item, same week and channel, sold alone (`item` line, no composite, not in a Try 2). 0 / NULL on 3,415 rows where it only sold in combos |
| `try2_vs_standalone_pct` | FLOAT | `(try2_avg_value - standalone_avg_price) / standalone_avg_price` |
| `built_at` | TIMESTAMP | Run stamp |

## Gotchas

- **Catering excluded** on both sides; stores 1111 / 999 excluded.
- **Chain-wide on purpose.** Store grain is 2.28M rows (8x `item_price_history`) for prices that are
  uniform across stores. A store-specific question goes to `order_lines`.
- **`standalone_avg_price` is gross per unit, not list price.** It includes modifier-free lines at
  list and any line-level oddities; for list price use `claude.item_price_history`.
- **Low p10 on soups** (Lobster Bisque Postmates p10 $0.00): a few lines carry $0 allocated value
  (mixed-soup flavours, comps). The average is the figure to quote.
- **Pre-2023-02-17** rev-centre names were ALL CAPS and the allocation filters mixed case, so the
  first six weeks may under-count. Use 2023-02-19 onward for trends.
- **Rebuilds restate history** whenever `order_marts` changes the allocation (as on 2026-12-02/03).
