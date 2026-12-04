# Data Dictionary: `marketing-data-442316.claude.item_price_history`

**One row per price an item held at a store in a price channel, with the dates it held it.** Authorized
view over [`sales_ops.item_price_history`](sales_ops.item_price_history.md). Build script:
[`sql/claude.item_price_history.sql`](../sql/claude.item_price_history.sql). Deployed 2026-12-03.

## Why it exists

`brink.brinkItems` holds only today's price, and it lags: Fountain Bev rings $3.19 at all 94 stores since
2026-01-19 while the master still says $2.99. So "what did this item cost on a date", "when did the price
change" and "what is the price today" had no reliable answer for a standard user. The parent table rebuilds
price history from the price actually rung on each sale line, every Monday (14:00 UTC = 07:00 MST /
08:00 MDT).

⚠️ **2026-12-04:** `is_active` is on the table because of a manual rebuild on 2026-12-03. The weekly
scheduled config has not yet been seen running that text (see the parent dictionary). If
`where is_active` fails with an unrecognized-name error after Monday 2026-12-07, the scheduled run
rebuilt the table from the older text: report it to the steward, do not fall back to `is_current`.

The `claude` dataset is authorized on `sales_ops` at the dataset level (`targetTypes: ["VIEWS"]`), so the
view inherited access with no extra grant.

## Columns

Identical to the [`sales_ops.item_price_history` dictionary](sales_ops.item_price_history.md): the view is
`select *` with nothing dropped, renamed or filtered. 271,335 rows = 271,335 in the parent, 23 columns both
sides (verified 2026-12-03). No partition column; it is small, full scans are fine. Adding a column to the
parent needs a redeploy of this view before `INFORMATION_SCHEMA` shows it.

## How to use it

- **Today's price list:** `where is_active`. Not `is_current`, which is the latest row ever seen for the
  item/store/channel and includes items unsold for years.
- **Price on a date:** `where date 'YYYY-MM-DD' between effective_from and coalesce(effective_to, current_date())`.
  Between the last qualifying week and today the row is the last known price, not a confirmed one.
- **Price changes:** `where price_seq > 1`; `price_change` / `price_change_pct` are against the prior row.
- **Always pick a `price_channel`.** In-Store, Digital, Catering, Fundraiser and each delivery app are priced
  separately; a chain-wide average across channels is not a real price.
- Resolve the item to `item_id` first (via `claude.items`); `item_name` is not a product key.
