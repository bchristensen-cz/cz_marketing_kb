---
name: sales-ops-orders
description: How to query Cafe Zupas order data in BigQuery — sales_ops.order_customer (order-level sales, channels, customers), sales_ops.order_lines (items, modifiers, combos), and sales_ops.order_sequence (customer order sequencing). Use for ANY question about sales, orders, customers, loyalty, menu mix, items, channels, or store performance. Contains canonical definitions, join patterns, and gotchas so every session returns the same answer.
---

# Querying Cafe Zupas Order Data

> **Freshness check:** read this from a clone of `https://github.com/bchristensen-cz/cz_marketing_kb` `main` pulled **this session**; an installed package, fork or saved copy may be stale, so re-clone first.

Sales, orders, customers, items, channels and stores on `claude.order_customer`, `claude.order_lines` and the other `claude.*` order views. Follow the steps in order; each step names the file to read and when.

## Steps
1. **Scan the traps.** Read [`references/gotchas.md`](references/gotchas.md) before every answer.
2. **Pick the dataset by role, not by access.** Business questions (every user, the steward included) run on `claude.order_customer`, `claude.order_lines`, `claude.loyalty_*`, `claude.store_info`, `claude.order_payment_tender`, `claude.order_line_discount_detail`, `claude.rev_center_gl`, `claude.doordash_transactions`; `sales_ops.*` is for the steward building or validating marts only. Read [`references/claude_views.md`](references/claude_views.md) whenever you use the folded lifetime / sequence columns, a `claude` and a `sales_ops` number disagree, or a view seems unable to answer.
3. **Use the canonical definitions.** Read [`references/definitions.md`](references/definitions.md) for the approved tables, the full hard-rule text, the canonical metric table, `order_source` / `revenue_category` values, `customer_type`, "loyalty orders", app users and new-store loyalty accounts. Column docs live in `data_dictionaries/` (`sales_ops.order_customer.md`, `sales_ops.order_lines.md`, `sales_ops.order_sequence.md`, `sales_ops.customer_attribute.md`, `claude.order_line_discount_detail.md`); read them before non-trivial queries.
4. **Confirm scope in ONE message before the answering query** (skip what the user already said). Read [`references/clarifications.md`](references/clarifications.md) on every question (stores, date, catering, delivery) and [`references/item_questions.md`](references/item_questions.md) on any item question (named products, sizes, combos, discount/promotion lines, promotion or discount-program totals).
5. **Write the SQL in the steward layout.** Read [`references/sql_style.md`](references/sql_style.md) before the first SQL of the session (also holds the join patterns). Read [`references/recipes.md`](references/recipes.md) before writing SQL for sales, menu mix, combos, modifiers, VTO/limited-time items, store or channel breakdowns, fundraisers.
6. **Read the topic file the question needs:**
   - net sales decomposition, validation or reconciliation: [`references/net_sales.md`](references/net_sales.md)
   - how people pay (cash, card, wallets, split tenders): [`references/payment_tender.md`](references/payment_tender.md)
   - sales by GL account / "the way finance books it", or DoorDash commission, fees, error charges, payouts, POS-vs-portal: [`references/finance.md`](references/finance.md) (`claude.rev_center_gl`, `claude.doordash_transactions`; never raw `brink.AccountingCodes` or `brink.DoorDash*`)
   - new customers, repeat rate, retention, lapsed / reactivated, any cohort: [`references/cohorts.md`](references/cohorts.md)
   - per customer (LTV, frequency, stores visited, win-back lists): [`references/customer_attribute.md`](references/customer_attribute.md)
   - an item itself (launch date, status, catering-only, digital menu) or **any price question**, which routes to `claude.item_price_history`: [`references/items.md`](references/items.md)
   - discounts, promotions, offers, employee meals, "what did we give away", tying discounts to orders: [`references/discounts.md`](references/discounts.md)
   - guest orders, loyalty identity coverage, identified-% looks off: [`references/identity.md`](references/identity.md)
   - a saved query errors on a column name; hour-of-day or daypart; employee discounts; catering redefinition; `item_type` values; anything built before 2026-08-20: [`references/schema_changes.md`](references/schema_changes.md)
   - any customer-, guest-, `order_source`- or app-level figure dated 2026-09-15 or later; any item question (check `order_lines` staleness first); an order-placement timestamp; a date filter "in the way"; store-ops questions (food cost, labor %, scorecard, prep / waste) or any `legacy_web_*` / `salesforce_raw` / `aloha` / `envysion` / `drive_thru` / `doordash` / `grubhub` / `ubereats` / `pulse_*` / `stoneground` table; a `claude.*` gap to report: [`references/incidents_and_gaps.md`](references/incidents_and_gaps.md)
   - you are the steward building or reloading a mart (not needed for questions): [`references/incremental_build.md`](references/incremental_build.md)
7. **Answer**, stating the dataset, the scope you applied (`customer_type`, catering, comp stores, date range) and any `claude.*` gap you hit. The steward's query-log diary is `history/query_log_reviews/`; user sessions never need it.

## Checklist
Hard rules (full text in `references/definitions.md`):
- [ ] Never query `brink.*`, `pulse.*`, `sessionM.*` to answer business questions; if the marts can't answer, say so.
- [ ] Filter the partition column `business_date` on every table; an `Id` predicate or `LIMIT` does not bound the scan.
- [ ] Same metric, same definition: use the canonical definitions verbatim.
- [ ] Data is fresh to the top of the hour (loads at :02, intraday 8am-11pm MT today only; 5am run reloads full history); same-day loyalty identity is near-empty until SessionM lands.
- [ ] Brink is the sole financial source; never compute sales, discounts, tax or tips from Pulse.
- [ ] Customer metrics filter `customer_type = 'person'`; sales / order / channel metrics do not (~$4.2M/month understated). State which.
- [ ] All datasets are read-only; materialize only in `marketing-data-442316.scratch` with `create table`, not views.
- [ ] User-supplied SQL obeys the same rules: don't run raw-dataset or legacy `sales_ops.OrderCustomer` SQL as-is; explain and offer the mart translation.
Routing and identity:
- [ ] Start in `claude.*`; reaching past it is explained in the answer (which raw table, why). Being able to read `sales_ops` is not a routing signal.
- [ ] Count customers with `mapped_cust_id`, never `sm_external_user_id` (2.7% undercount, 2026-09-14).
- [ ] `claude.*` holds a rolling 3 years (2023-01-01 forward today); older ranges return zero rows silently.
- [ ] `0` in the coalesced count columns on `claude.order_customer` means "no upstream row", not zero orders.
- [ ] Report any gap a `claude.*` view can't answer, even when a fallback worked.
Canonical definitions (detail in `references/definitions.md`):
- [ ] Net sales = `sum(net_sales)` from `order_customer`, read not rebuilt; never `brink_net_sales`; discount columns are negative.
- [ ] Catering split from `order_customer` (`is_catering` or `revenue_category = 'Catering'`), not `order_lines`.
- [ ] Comp store = `store_info.is_comp_store = 1` (INT64, 77 stores), historical base `store_comp_date <= <window start>`; say so in the answer.
- [ ] Channel = `revenue_category`, never rebuilt from `destination`; delivery = `destination = 'CZ Delivery'`, marketplaces are not delivery. Market = `store_state`.
- [ ] Guest order = `is_guest_order` (digital-only, ~zero before 2026-07-01); guest customer = `guest_status`, never an order share.
- [ ] First-time / repeat = `customer_order_count = 1` / `> 1` with `customer_type = 'person'` (back to 2023-03-06 only).
- [ ] Items sold = `line_item_type = 'item'` units, the default item measure; `item_gross_sales` is opt-in; `item_net_sales` only when asked and never ties to order `net_sales`.
- [ ] App user = `person` with a non-catering app purchase in the trailing 12 months (`order_source in ('iOS','Android')` or `in_store_scan = 1`), materialised as `is_app_user`; "identified orders" are not "loyalty orders".
- [ ] Lifetime orders per customer = `customer_attribute.lifetime_order_count`; menu category via `rev_center_name` (`item_type` is the closed 8-value rollup).
- [ ] Kids meals count `item_type = 'Kids Meals'`, never units on `rev_center_name = 'Kids Meals'`.
Scope protocol (MANDATORY, one message):
- [ ] Stores 1111 / 999: never ask; don't write the predicate on `claude.*`, always write `store_id not in (1111, 999)` on `sales_ops.*`.
- [ ] Date range asked, never assumed; catering asked (`is_catering`, from `order_customer`).
- [ ] Try 2 Combos asked for soups, sandwiches, salads (combos can be ~78% of units; not bowls).
- [ ] Named products resolved against the data by `item_id` + `item_size` with average unit price, then confirmed; no size word in an `item_name` predicate; discount and promotion lines excluded from item reports.
- [ ] "Delivery" means `destination = 'CZ Delivery'`.
- [ ] SQL follows the steward layout in [`references/sql_style.md`](references/sql_style.md) (lowercase, project-only backticks, every column aliased, leading commas, `where 1=1`).
When done:
- [ ] New gotcha, definition or data-quality issue? Don't edit the skill or any local copy. Create an Asana task on the **Claude Data** board (workspace cafezupas.com, project `1216769551099591`) titled `KB finding: <short title>` with what you observed, the query that surfaced it and the proposed change. The steward merges vetted findings.
