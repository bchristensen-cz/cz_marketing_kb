# `sales_ops.items` — the item-grain table

> Part of the `sales-ops-orders` skill. Read `../SKILL.md` first; this file is loaded on demand. **Read it when:** the question is about an item itself: launch date, price, status, catering-only, digital menu.
> Content moved verbatim from `SKILL.md` on 2026-10-07 (progressive-disclosure restructure); the rules and dates inside are unchanged.

## `sales_ops.items` — the item-grain table (new 2026-09-14)

**Reach for this before writing your own `group by item_id` over `order_lines`.** If a question
is about an *item* rather than about sales — what is it, what size, what does it cost, when did
it launch, is it still selling, is it catering-only, is it on the app — the aggregate already
exists and every session gets the same answer from it. One row per Brink `item_id`, 3,260 rows
(2026-12-04), rebuilt daily at 13:30 UTC (06:30 MST / 07:30 MDT). Built on `sales_ops.item_daily` (item × day, partitioned on
`business_date`), which is also the right table for an item trend line.

| Need | Column |
|---|---|
| Resolve a name to the real SKU | `item_id`, `item_name`, `item_size`, `avg_unit_price_90d` (outside Try 2) |
| What it earns inside a Try 2 | `try2_avg_value_90d`, `units_try2_90d` (weekly detail: `claude.try2_component_price`) |
| Is it still on the menu | `item_status` (`selling` / `dormant` / `discontinued` / `never_sold`), `stores_selling_28d` |
| When did it launch | `launch_date` (chain rollout) vs `first_sold_date` (first sale anywhere) |
| Price | **Not here: use `claude.item_price_history`** (section below). `current_price` / `price_min` / `price_max` come from the Brink master and lag what stores ring |
| Catering-only SKU | `is_catering_item` (60 ids), `catering_unit_share` |
| Sold as a modifier, not an item | `sold_as` |
| Digital menu | `pulse_item_id`, `is_on_digital_menu`, `pulse_category_name` |

`items.item_name` and `items.item_size` match the `order_lines` values for the same id on
`item` and `modifier` lines, so the join on `item_id` is safe and no re-derivation is needed
(2026-11-16 to 11-29: 0 size mismatches; 4 store-ambiguous ids / 14 lines differ on name at
one or two stores). Fee, tip and gift-card ids are `Not Sized` here but `Not Applicable` on the line,
so never join on (`item_id`, `item_size`) across those line types.

Three things to know before using it:

1. **`item_name` is still not a product key.** That rule does not change because a dimension
   exists. Resolve to `item_id` first; `items` just makes resolving cheap, and
   `avg_unit_price_90d` next to each candidate is what makes a wrong pick visible.
2. **96 item_ids carry different products at different stores** (`640934279` is
   `Combo Turkey Cranbry Sand` at 37 stores and `Combo Turkey Avocado Club` at 29). The table
   publishes the most-stores name and flags the rest with
   `is_name_ambiguous_across_stores`. A store-specific question cannot be answered from this
   table.
3. **Join it only to sellable lines.** On `discount` / `promotion` / `surcharge` lines
   `order_lines.item_id` is a DiscountId / PromotionId / SurchargeId, not an item id.

`launch_date` is **derived**: the first business date the item sold in at least 25% of the
stores it ever reached. Brink itself carries no item dates — `CreatedTime`, `StartDate`,
`EndDate` and `LastEditedTime` are blank or NULL on all 214,182 master rows. 1,565 of 2,234
sold items have `launch_date` later than `first_sold_date`, so quoting the wrong one turns a
three-store test into a chain launch.

`has_ever_sold` is the filter that matters, not `is_active_anywhere`: 1,008 ids have never
sold and 962 of those are still Active in Brink, most of them POS config artifacts
(`*** For 31 ***` guest-count markers, `** DEST TRAY **`).

Full column list: [`data_dictionaries/sales_ops.items.md`](../../../data_dictionaries/sales_ops.items.md)
and [`data_dictionaries/sales_ops.item_daily.md`](../../../data_dictionaries/sales_ops.item_daily.md).

Both tables have `claude` views since 2026-10-26: `claude.items` (straight pass-through) and
`claude.item_daily` (rolling 3-year window, same rule as the order views). Standard users read
those; the `ask-a-data-question` validation step (Step 4) benchmarks every item number against
them. Dictionaries: [`claude.items.md`](../../../data_dictionaries/claude.items.md),
[`claude.item_daily.md`](../../../data_dictionaries/claude.item_daily.md).

## Price questions: `claude.item_price_history` (new 2026-12-03)

**Every menu-price question goes to `claude.item_price_history`**: what does X cost, what did it
cost on a date, when did the price change, by how much, how prices differ by store or channel.
One row per item x store x `price_channel` x price, with `effective_from` / `effective_to`,
rebuilt weekly on Mondays (schedule created 2026-12-02; first Monday run due 2026-12-07, so the fire time is not yet observed) from the price actually rung on each sale line. Dictionary:
[`claude.item_price_history.md`](../../../data_dictionaries/claude.item_price_history.md).

Do **not** answer price from any of these:

| Source | Why not |
|---|---|
| `items.current_price`, `order_lines.price`, `brink.brinkItems.Price` | The Brink master, today only, and stale. Of the In-Store prices rung in the week ending 2026-11-29, only 3,226 of 7,002 matched it (none below, 3,763 above); online, 19,276 of 60,441 Pulse lines. Fountain Bev rings $3.19 at 94 stores since 2026-01-19, the master says $2.99 |
| `item_gross_sales / qty` | `qty` is gross ÷ master price, so it reconstructs the master price by construction (see `item_questions.md`) |
| `avg_unit_price_90d` | Gross per unit outside a Try 2 (since 2026-12-08), still blended across channels, catering boxes and modifier lines. Fine for spotting a wrong SKU pick, never a menu price |

Rules:

1. **Resolve the item to `item_id` first** (this file, above). `item_name` is not a product key.
2. **Today's price = `where is_active`**, never `is_current`. `is_current` is the latest row ever
   seen and includes items unsold for years (89,048 of 102,047 on 2026-12-03).
3. **Price on a date:** `date 'YYYY-MM-DD' between effective_from and coalesce(effective_to, current_date())`.
4. **Pick a `price_channel`.** `In-Store` and `Digital` carry the same price (all 2,537 active
   pairs identical on 2026-12-03, and Pulse's own `order_items.price` matched the Digital row on
   50,926 of 50,926 lines), so "online vs in-store" is not a price difference. The third-party
   apps (`DoorDash`, `UberEats`, `GrubHub`, `Postmates`, `Google`) and `Catering` are priced
   separately. Never average across channels.
5. **Prices vary by store.** A "chain price" is the most common active price across stores;
   show the store count at each price rather than an average.
6. **It is list price**, before modifier upcharges, discounts and combo allocation. Combo
   components (Try 2, Kids Combo entrées) are not in the table: Brink rings them at $0. The Try 2
   Combo itself is (any `item_name = 'Try 2 Combo'` id: $13.29 In-Store / Digital, $16.61
   DoorDash / UberEats / GrubHub on 2026-12-06). For what an entrée is worth **inside** a Try 2,
   use `claude.try2_component_price` (next section).
7. **Not every item has a row**: a week needs at least 5 lines with one price at 70% or more to
   count, so very low-volume items may have no active row. Say so; do not fall back to the
   master price silently.

```sql
-- current price of an item by store, one channel
select
h.store_id
, h.store_name
, h.price
, h.effective_from
, h.prior_price
from `marketing-data-442316`.claude.item_price_history h
where h.item_id = 642351124
and h.price_channel = 'In-Store'
and h.is_active
order by h.store_id
```

```sql
-- every price change for an item, chain view: how many stores moved, when, to what
select
h.price_channel
, h.prior_price
, h.price
, min(h.effective_from) as first_store_date
, max(h.effective_from) as last_store_date
, count(distinct h.store_id) as stores
from `marketing-data-442316`.claude.item_price_history h
where h.item_id = 642351124
and h.price_seq > 1
group by 1, 2, 3
order by first_store_date
```

## Try 2 component value: `claude.try2_component_price` (new 2026-12-08)

"What is a sandwich / soup / salad / bowl worth inside a Try 2" goes here. One row per week
(ending Sunday) x `item_id` x `price_channel`, chain-wide, catering excluded, from 2023-01-08.
Rebuilt Mondays as the second statement of the `item_price_history` script. Dictionary:
[`sales_ops.try2_component_price.md`](../../../data_dictionaries/sales_ops.try2_component_price.md).

- **It is an allocation, not a price.** Brink rings every component at $0. The order build pools the
  combo price, leaves a premium upcharge on its entrée and splits the rest by regular price, so the
  value depends on the **partner** item. Quote `try2_avg_value` with the p10 / p90 spread, never as
  "the Try 2 price of X".
- **Compare within a channel**: `standalone_avg_price` and `try2_vs_standalone_pct` sit on the same row.
  Week ending 2026-12-06, In-Store: Turkey Bacon Avocado $7.34 in Try 2 vs $8.39 alone (-12.5%),
  Brisket Grilled Cheese $8.41 vs $9.39 (-10.4%), Lobster Bisque (half) $5.58 vs $6.19 (-9.9%).
- `combo_price` = the most common Try 2 Combo price across stores that week in that channel.

```sql
-- what an entree earns inside a Try 2 vs alone, last 4 complete weeks, In-Store
select
t.item_name
, t.item_size
, sum(t.try2_units) as try2_units
, round(sum(t.try2_avg_value * t.try2_units) / sum(t.try2_units), 2) as try2_avg_value
, round(sum(t.standalone_avg_price * t.standalone_units) / nullif(sum(t.standalone_units), 0), 2) as standalone_avg_price
from `marketing-data-442316`.claude.try2_component_price t
where 1=1
and t.price_channel = 'In-Store'
and t.week_ending >= date_sub(last_day(date_sub(current_date('America/Denver'), interval 7 day), week(monday)), interval 21 day)
group by 1, 2
order by try2_units desc
```
