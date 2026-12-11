# Channel values, `customer_type` and the app-user definition

> Part of the `sales-ops-orders` skill. Read `../SKILL.md` first; this file is loaded on demand. **Read it when:** the full text of a hard rule, an approved-table description or a canonical metric definition is needed; the question uses `order_source` / `revenue_category` values, customer types, "loyalty orders", or app users / app purchase modes.
> Content moved verbatim from `SKILL.md` on 2026-10-14 (router split); the rules and dates inside are unchanged.
> The first three sections below moved verbatim from `SKILL.md` on 2026-12-11 (steps + checklist restructure).

## The five approved order tables

Project: `marketing-data-442316`. The five approved tables for order/sales analysis:

- **`sales_ops.order_customer`** — one row per order. Sales, channel, customer identity. Default table for sales/order/customer questions.
- **`sales_ops.order_lines`** — one row per line element. Menu mix, items, modifiers, combos.
- **`sales_ops.order_sequence`** — one row per order that has a `mapped_cust_id` (all customer types). Order sequencing, recency, lifetime counts.
- **`sales_ops.customer_attribute`** — **one row per customer** (person only). Lifetime and trailing-window aggregates. Use it for any "per customer" question — LTV, frequency, lapsed cohorts, store affinity — instead of re-aggregating `order_customer` by hand.
- **`sales_ops.order_line_discount_detail`** — **one row per discount COMPONENT** (not per line, not per order). Discounts and promotions with loyalty / offer attribution. Users query **`claude.order_line_discount_detail`**.

Full column docs in `data_dictionaries/`: `sales_ops.order_customer.md`, `sales_ops.order_lines.md`, `sales_ops.order_sequence.md`, `sales_ops.customer_attribute.md`, `claude.order_line_discount_detail.md`. Read them before writing non-trivial queries.

## Hard rules (consistency guarantees), full text

1. **Never query upstream/raw datasets** (`brink.*`, `pulse.*`, `sessionM.*`) to answer business questions. They contain voided rows, duplicates, and unfiltered records that these marts already handle. If the marts can't answer the question, say so — don't improvise from raw tables.
2. **Always filter the partition column** on every table. It is **`business_date` everywhere** on the documented marts. Never run unbounded scans. **A non-partition predicate is not a substitute for the date** — filtering by `Id` alone still reads every partition, and `LIMIT` does not bound bytes; see the 2026-08-18 finding in `references/incidents_and_gaps.md` ("Commenting out the date filter is not widening the search").
3. **Same metric, same definition.** Use the canonical definitions below verbatim.
4. Data is fresh as of the top of the current hour (loads run at minute :02, intraday 8am–11pm MT reload today's date only; hours 0–4 and 6–7 skip). **Since 2026-09-08 the order marts are one chained scheduled query (`sql/sales_ops.order_marts.sql`) and the 5am run reloads FULL history**, so yesterday and older is stable after 5am. Loyalty identity (`sm_email`, `sm_external_user_id`, `in_store_scan`) on the current business date is near-empty until SessionM's daily load lands.
5. **Brink is the sole financial source of truth** (steward rule 2026-07-23). Pulse is a helper for digital order/customer metadata only — never compute financials (sales, discounts, tax, tips) from Pulse data.
6. **Customer metrics require `customer_type = 'person'`** (steward rule 2026-07-24). Customer counts, frequency, retention, cohorts, LTV, first-time vs repeat → filter it; without it the numbers are materially wrong. Sales / order / channel metrics → do **not** filter (that would understate sales by ~$4.2M/month). State which you did. "Identified orders" (`mapped_cust_id is not null`) are not "loyalty orders". Detail: `references/definitions.md`.
7. **All datasets are read-only.** If you need to materialize a table, create it ONLY in `marketing-data-442316.scratch` — the single writable dataset; tables there auto-expire after 7 days. Use `create table scratch.x as ...`, not views.
8. **User-supplied SQL follows the same rules as SQL you write** (steward rule 2026-08-05). `brink.*`, `pulse.*`, `sessionM.*`, `staging.*`, `braze_stream.*` and the legacy `sales_ops.OrderCustomer` table are exactly as off-limits pasted as they are generated. Don't run it as-is — explain why and offer the mart translation: first-order cohorts and time-to-second-order from `claude.order_customer`'s `customer_order_count` / `days_since_prev_order` and `customer_attribute`; offer redemptions from `claude.loyalty_offer_usage`; promotion names from `order_lines` `line_item_type = 'promotion'`.

## Canonical metric definitions

| Metric | Definition |
|---|---|
| Net sales | `sum(net_sales)` from `order_customer` — **read the column, never rebuild it.** Do NOT use `brink_net_sales`: it is the steward's own cross-check, **not an accuracy reference**, and not exposed on the `claude` view (steward ruling 2026-08-21). Discount columns are stored **negative**. See `references/net_sales.md` |
| Gross sales | `sum(gross_sales)` from `order_customer` |
| Order count | `count(*)` from `order_customer` (or `count(distinct brink_order_id)`) |
| Average check | `sum(net_sales) / count(*)` from `order_customer` |
| Identified customers | `count(distinct mapped_cust_id)` where `mapped_cust_id is not null` **and `customer_type = 'person'`** |
| Guest orders | `is_guest_order = true` (BOOLEAN). **Digital-only and effectively zero before 2026-07-01** — `false` is the default, not "logged in". Always state the denominator |
| Catering | `is_catering = true` for the business line; `revenue_category = 'Catering'` for channel reporting. **Equivalent on `order_customer` since 2026-08-17.** **Use `order_customer`, not `order_lines`** for the catering split |
| Comp store | **`store_info.is_comp_store = 1`** (77 stores). **INT64, never `= true`.** Say "comp stores only (`is_comp_store = 1`), 77 stores" in the answer. For a *historical* comp base use **`store_comp_date <= <window start>`**. **Never** `store_open_date <= <cutoff>`, never "traded in both windows". Rule: a store comps on the first Jan 1 after 18 months of trading |
| Channel | `revenue_category` (In-Store, Digital, Third_Party, Catering, Fundraiser). Values: `references/definitions.md`; never rebuild it from `destination` |
| Delivery (first-party) | `destination = 'CZ Delivery'` (steward rule 2026-08-04). Marketplace orders (`revenue_category = 'Third_Party'`) are NOT "delivery" unless explicitly requested |
| Digital source | `order_source` (NULL = in-store POS) |
| App user | A `person` customer with a **non-catering app purchase in the trailing 12 months** (`order_source in ('iOS', 'Android')` **or** `in_store_scan = 1`). A session alone does not qualify. Materialised as `is_app_user` / `app_purchase_mode`. Rules and canonical query: `references/definitions.md` |
| Guest customer | **`customer_attribute.guest_status`** (steward decision 2026-09-22): `guest` / `converted_guest` / `account`. Exposed on `claude.order_customer`. `is_guest_order` stays the ORDER flag; never call an order-level share a "guest customer" count. Filter `first_order_date >= '2026-07-01'` for the relaunch cohort |
| First-time order | `customer_order_count = 1` **with `customer_type = 'person'`** — only back to 2023-03-06 |
| Repeat order | `customer_order_count > 1` **with `customer_type = 'person'`** |
| New-store loyalty accounts | Accounts the store **acquired** (`customer_order_count = 1` at that store), never distinct customers seen. Run `sql/analysis/new_store_loyalty_benchmark.sql`; cohort, week anchor and the open guest question: `references/definitions.md` |
| Lifetime orders per customer | **`customer_attribute.lifetime_order_count`** (`order_sequence.lifetime_customer_order_count` was DROPPED 2026-07-29) |
| Items sold | `order_lines` where `line_item_type = 'item'`, measure `sum(qty)` or `count(*)`. **The default measure for item questions** |
| Item sales | `sum(item_gross_sales)` from `order_lines`. **Opt-in, not the default** — combo pricing distorts it |
| Item net sales | `sum(item_net_sales)` from `order_lines` — safe to report **when asked**. Does **not** reconcile to order-level `net_sales`; say so in the same breath |
| Menu mix name | `item_name` (size-stripped) + `item_size`; resolve to `item_id`. Menu category via `rev_center_name` (`item_type` is only the closed 8-value rollup). **Kids meals: count `item_type = 'Kids Meals'`, never units on `rev_center_name = 'Kids Meals'`** (header + selections, 2-3x) |

### Canonical `order_source` and `revenue_category` values (verified 2026-07-27)

Do not guess these, and do not rebuild the channel rollup yourself. Live values on a normal business day:

| `order_source` | Usual `revenue_category` | Note |
|---|---|---|
| `NULL` | In-Store (also Fundraiser, rare Third_Party) | In-store POS order |
| `Checkmate` | Third_Party | itsacheckmate aggregator feed (DoorDash/UberEats/GrubHub/Postmates) |
| `iOS` / `Android` | Digital (also Fundraiser, since D-055) | Native app |
| `Mobile Web` / `Web` | Digital (also Catering) | Web ordering; `Web` + Catering = online catering |
| `Outdoor Kiosk` | **In-Store** | Shared kiosk terminal — pairs with `customer_type = 'kiosk'`. Do NOT count as Digital |
| `Operator` | Catering (some Digital/In-Store) | Phone/manual order entry |
| `ezcater` | Catering | ezCater marketplace |

**Anti-pattern — do not reconstruct `revenue_category` from `destination`.** `revenue_category` is the canonical rollup and is already on `order_customer`. Hand-rolled `case when destination like '%Cater%' … end` classifiers were observed in analyst SQL 2026-07-27; they drift from the mart and are only needed on the legacy `OrderCustomer` table, which you should not be using. If a destination isn't landing in the category you expect, raise it as a `KB finding:` task instead of writing your own CASE.

### Fundraiser = destination OR the Pulse flag (D-055, 2026-11-06)

`revenue_category = 'Fundraiser'` when the Brink destination is `Fundraiser` / `Fundraiser Drive-Thru`, **or** `pulse.orders.is_fundraiser = 1` on the matching Pulse order. Order of tests in the build: catering (destination, Pulse flag, store 50) first, then Fundraiser destination, then the Fundraiser flag, then Digital / In-Store / Third_Party. Consequences:

- **Flagged online orders left Digital.** Almost every flag-only fundraiser order is an app or web order (Online Takeout, Good Life Lane, Curbside, CZ Delivery); a few hundred a year are Outdoor Kiosk Drive Thru orders that left In-Store. Flag-only orders per year: 2023 4,219 / 2024 7,763 / 2025 8,699 / 2026 through 11-05 6,807. Digital order counts and digital mix for 2023+ are lower than anything quoted before 2026-11-06.
- **The flag exists from 2023 only.** 2018-2022 Fundraiser is destination-only, so a fundraiser YoY that crosses 2022 -> 2023 is not like for like. Say so, or compare destination-only (`destination in ('Fundraiser','Fundraiser Drive-Thru')`) for that pair.
- **A Pulse feed stall drops the flag.** Orders missing from `pulse.orders` (e.g. the 2026-09-15 outage, `incidents_and_gaps.md`) fall back to their destination channel, normally Digital.
- **Still no event calendar.** The flag marks the order, not the event; fundraiser nights are still inferred from order volume.
- Never rebuild this from `destination`; read `revenue_category`.
- **In-store vs takeout within Fundraiser (D-066, 2026-12-09):** `case when oc.order_source is null then 'in-store' else 'takeout' end`. A register order is in-store; any digital or kiosk source is takeout. Use this instead of splitting Fundraiser by another channel's share.

### Channel: catering / in-store / takeout (D-069, 2026-12-09)

Three buckets, tested in this order on `order_customer` (`order_lines` has no `destination`; join on `brink_order_id` + `business_date`):

```sql
, case
	when oc.revenue_category = 'Catering' then 'catering'
	when oc.revenue_category = 'Fundraiser' and oc.order_source is null then 'in-store'
	when oc.revenue_category = 'Fundraiser' then 'takeout'
	when oc.destination = 'To Stay' then 'in-store'
	else 'takeout'
  end as channel
```

Catering goes first because a few catering orders carry `To Stay` (9 in the week of 2026-11-30). Drive-thru, delivery and third party all land in takeout; use the drive-thru list below when that cut is wanted.

When third party and CZ Delivery must show on their own rows, put them ahead of the D-069 chain (steward's shape, 2026-12-10): `when oc.revenue_category = 'Third_Party' then 'third-party' when oc.destination = 'CZ Delivery' then 'delivery'`, then the Fundraiser / `To Stay` / else-takeout tests unchanged. Test `revenue_category`, not a hand-typed list of delivery-partner `destination` values plus `order_source = 'Checkmate'`.

### "Drive-thru" = four `destination` values (steward definition 2026-10-30, cz-dashboard Platform panel)

`revenue_category` has no drive-thru bucket, so a drive-thru question is the one case where `destination` is the right column. Use exactly this list, on `order_customer` (or joined to it), with catering excluded as usual:

```sql
and oc.destination in ('Drive Thru', 'Good Life Lane', 'DT Order', 'Kiosk Drive Thru')
```

| `destination` | What it is |
|---|---|
| `Drive Thru` | kiosk-from-the-car orders and register-keyed window orders |
| `Good Life Lane` | mobile-thru: ordered on app / web, picked up in the lane |
| `DT Order` | register drive-thru, last seen 2026-08-15 |
| `Kiosk Drive Thru` | the kiosk's name until 2023-02-14 |

Not drive-thru: Curbside and `Fundraiser Drive-Thru`. The path (mobile-thru / kiosk / register) is `order_source`, read alongside, not a different destination list. Source of record: `cz-dashboard/sql/26_platform_day.sql` (`dashboard.platform_day.dt_orders`), so a chat answer and the wall board agree. Do not substitute Brink `DestinationId` lists or a `like '%drive%'` match (both seen in user SQL 2026-10-30); the like-match drags in `Fundraiser Drive-Thru`.

### Tips: three columns on `order_customer`, never raw `brinkOrderPayment` (added 2026-11-03, query-log review)

Tips are already in the marts. A tip question reads `order_customer` (or `claude.order_customer`), filtered on `business_date` as usual:

| Column | Mechanism |
|---|---|
| `total_tip_amount` | tips entered on the payment (`brinkOrderPayment.TipAmount`, deleted payments excluded by the build) |
| `total_delivery_tip_amount` | tips rung as the delivery-tip item (item id 640943560) |
| `total_other_tip_amount` | tips rung as any other tip item |

These are separate mechanisms (see the `sales_ops.order_customer` dictionary): report them side by side and do not add them blindly. At line level the tip items are `order_lines` rows with `line_item_type = 'tip'` (names seen in user SQL: `CZ Tip`, `Touch Ordering Tip`); read `amount` and keep them out of any sales sum. Seen 2026-11-02: an analyst rebuilt payment tips from raw `brinkOrderPayment` + `brinkOrder` because no skill pointed here. Tip **distribution to employees** (`brink.TipDivisionForEmployeeReport`) and labor hours are not in the marts: that is an open scope call (Asana 1220138577786046), so say so rather than querying raw.

### New-store "loyalty accounts" = accounts the store ACQUIRED (steward definition 2026-09-16, week anchor 2026-10-22; added here 2026-11-04, query-log review)

The board's new-store loyalty metric counts customers whose **first-ever Zupas order** was at that store: `customer_type = 'person'`, `mapped_cust_id is not null`, `customer_order_count = 1`, `business_date >= store_open_date`. It is **not** `count(distinct mapped_cust_id)` of everyone who ordered there: in an existing market about half the guests transfer in from nearby stores, so the two differ by store in a way that looks like noise. Because `customer_order_count = 1` is true for one order per customer chain-wide, a customer is counted at one store in one week only.

Canonical query: **`sql/analysis/new_store_loyalty_benchmark.sql`** in this repo. Run it (set `as_of` to the period end, add the new store to the focus list) instead of rebuilding it, so a chat answer matches the slide.

| Choice | Canonical |
|---|---|
| Benchmark | median (`percentile_cont`, per week) of the 12 non-campus 2023-2024 openings: 172, 171, 178, 173, 174, 177, 175, 176, 181, 180, 182, 183. Left out on purpose: 169 (opened before the 2023-03-06 `order_sequence` floor), 50 (not a store), 184 and 185 (Dec-2024 openings into the holiday trough) |
| Weeks | Mon-Sun fiscal weeks since the opening week: `date_diff(date_trunc(acq_date, week(monday)), date_trunc(store_open_date, week(monday)), week) + 1`. Not open-date anniversaries, which leave the final bucket partial |
| Day-N reads | a day count. A store younger than N days shows blank, never a partial figure |
| Running total | bucket acquisitions by week, then a running `sum() over`. Never add up weekly `count(distinct mapped_cust_id)`, which double counts every returning guest |
| Guest first orders, catering | the recipe filters **neither**. Say so when quoting it |

Seen 2026-11-03 (MCP): an analyst rebuilt this metric from scratch with three different choices, each of which moves the number: first orders with `is_guest_order = true` excluded, a benchmark of every 2024+ opening (including campus stores and 184/185), and day-80/89 windows. **Whether guest-checkout first orders (live since 2026-07-01) should count as "loyalty accounts" is an open steward question.** Until it is ruled, use the recipe as written and state that guests are included. The same SQL split out "new app accounts" (first order non-catering with `order_source in ('iOS', 'Android')` or `in_store_scan = 1`). That mirrors the app-user rule below but is not a ratified metric, so label it as the analyst's cut.

### The `customer_type` rule (steward rule 2026-07-24)

`order_customer.customer_type` classifies the customer **on each order** as `person`, `kiosk`, `internal`, or `aggregator` (NULL when unidentified). **38% of identified orders belong to non-person ids** — shared outdoor-kiosk terminal accounts, employee/developer accounts, and the third-party ordering funnel (ezcater / doordash / itsacheckmate), dominated by pulse id `19192` at ~108K orders a month across 89 stores.

- **Customer-level metrics** (customer counts, frequency, retention, cohorts, LTV, first-time vs repeat) → filter `customer_type = 'person'`. Without it the numbers are materially wrong, not slightly off.
- **Sales / order / channel metrics** → do **not** filter. Those are real orders and real revenue; excluding them understates sales by ~$4.2M/month.

State which you did whenever it affects the answer.

> **⚠️ Anti-pattern — "loyalty orders" is NOT `mapped_cust_id is not null`** (observed in analyst MCP SQL 2026-08-11, labeled `loyalty_orders`). An *identified* order is not a *loyalty* order: `mapped_cust_id` is populated on kiosk, internal and aggregator orders too (38% of identified orders — the aggregator id alone is ~108K orders/month), so this definition counts DoorDash feed orders as "loyalty." Call `mapped_cust_id is not null` what it is — **identified orders** — and note that the KB has no canonical "loyalty order" metric on `order_customer` yet: loyalty *membership* lives in `claude.loyalty_user` / `account_type`, and in-store scan reporting currently lives only in the steward's QuickSight tables (`shared_datasets.qs_in_store_app_scans_by_store`, undocumented — Asana 1216920434852093). If a user asks for loyalty penetration, surface that gap instead of quietly substituting identified-order share.

**It's order-level, not customer-level** (steward decision 2026-07-27). The same `mapped_cust_id` can carry different types across its orders — June 2026: 30 ids / 108,313 orders, with `19192` splitting 107,807 `aggregator` + 196 `person`. This is deliberate: `19192` doesn't exist in `pulse.customers` (dev ticket open), so there's no reliable customer-level attribute to collapse onto. Practical effect: `count(distinct mapped_cust_id) where customer_type = 'person'` slightly overcounts. Filtering *orders* by `customer_type = 'person'` is still the correct rule. `order_sequence` applies its own customer-level guard, so sequencing and lifetime counts are unaffected.

### "App user" is a canonical customer definition (steward decision 2026-09-17, revised 2026-09-22)

An **app user** is a `person` customer with an **app purchase in the trailing 12 months**: at
least one **non-catering** `claude.order_customer` row (`is_catering = false`) with
`order_source in ('iOS', 'Android')` **or** `in_store_scan = 1`. The steward's stated assumption
is that an in-store loyalty scan is made with the app, so **a scan counts as an app purchase** for
this definition. State that assumption whenever the scan share matters to the answer.

> **Revision 2026-09-23 (steward): catering orders never make an app user.** The app supports
> catering ordering (about 8,000 iOS/Android catering orders a year), so 1,433 catering-only
> accounts (970 on consumer email domains, $3.0M of catering) were qualifying as app users through
> `order_source = 'iOS'` and sitting inside `app_orders_only`. The definition is about the in-store
> customer relationship, so `is_catering` orders are excluded from both halves of the test.

> **Revision 2026-09-22 (steward): opening the app is not using the app.** From 2026-09-18 to
> 09-21 the definition had a second test, a native-app `braze.app_sessionstart` in the trailing
> 90 days, and a customer who only browsed qualified as `session_only`. That test is retired.
> Sessions are still measured (`is_app_session_user`, `app_session_days_l90`) and still split
> app users into `purchase_and_session` vs `purchase_only`, but a session never makes someone an
> app user. Anything quoted between 09-18 and 09-21 (for example 468,851 app users on 09-17)
> included 23k to 51k session-only people and is not comparable to figures under this text.

The window anchors to `current_date('America/Denver')` unless the question names an as-of date,
in which case substitute that date and say so.

**Three app-purchase modes** (steward decision 2026-09-22, materialised as `app_purchase_mode`):
`app_orders_and_scans` (both in the 12 months), `app_orders_only`, `scans_only`. Mutually
exclusive. Report them alongside the headline when value is the question: on the window ending
2026-09-14 (`claude/app-segments-value-2026-09-22.md`, Analysis project) the both group was
107,377 customers at 9.54 orders and $219.56 a year ex catering, 23% of app users and 44% of
app-user restaurant sales; `app_orders_only` (139,891) and `scans_only` (170,412) were near
twins at 3.97 vs 4.03 orders and $96.69 vs $92.31 a year, and 81% of scans-only customers have
never placed an app order in their lifetime.

**Rules and gotchas**

- **It is a customer-level metric**, so `customer_type = 'person'` applies to the order side
  (kiosk, internal and aggregator ids never qualify). Report `count(distinct mapped_cust_id)`.
- **What is deliberately NOT in the definition:** native-app sessions (since 2026-09-22), in-app
  message or content card impressions and clicks, push opens, and any share-of-orders threshold.
  Keep those as engagement metrics measured *within* the app-user population. A "50%+ of orders
  via the app" cut is **not canonical**; if someone asks for it, present it as a labelled fork
  ("app-primary") and never substitute it for the definition above.
- **This is not "loyalty member", "digital customer" or "app orders".** Loyalty membership
  lives in `claude.loyalty_user`; "digital" is `revenue_category = 'Digital'`; and a
  channel question about **app orders** is `order_source in ('iOS', 'Android')` on orders,
  with no scan component and catering included unless the question excludes it. The
  scan-as-purchase assumption and the catering exclusion are for the customer definition only.
- **"App openers" / "installed but not buying"** is a real question but a different population:
  `is_app_session_user and not is_app_user` on `customer_attribute` (27,512 on the 2026-09-21
  build) plus session users with no identified order at all (~23k, only reachable through the
  Braze CTE below). On the window ending 2026-09-14, 49,236 such people existed, 6,228 (13%) had
  ordered on the web, $0.4M. Label it as its own thing, never as a kind of app user.
- **`platform` is the whole game on the Braze side** whenever sessions are measured.
  `app_sessionstart` is not app-only: the web SDK and landing pages log to the same table.
  Trailing 90 days measured 2026-09-17, `cafe_zupas` workspace: **web 1,132,440 users**,
  ios 257,285, android 63,241, landing_page 3,454. Braze platform values are **lowercase**
  (`'ios'`, `'android'`); the order-mart values are **mixed case** (`'iOS'`, `'Android'`). Join
  on `safe_cast(s.external_user_id as int64) = oc.mapped_cust_id`, never on email.
- **Materialised on `sales_ops.customer_attribute` since 2026-09-18, revised 2026-09-22:**
  `is_app_user`, `app_user_type` (`purchase_and_session` / `purchase_only` / NULL),
  `app_purchase_mode` (`app_orders_and_scans` / `app_orders_only` / `scans_only` / NULL),
  `is_app_purchaser` (now identical to `is_app_user`), `is_app_session_user`, `app_orders_l12m`,
  `in_store_scans_l12m`, `app_session_days_l90`, the three `last_*_date` columns and two lifetime
  counts, rebuilt daily at 11:20 UTC (04:20 MST / 05:20 MDT) with windows anchored on
  `attribute_asof_date`. In standard time that is before the 05:02 MT mart rebuild, so treat
  the values as one day older than `attribute_asof_date` (see `customer_attribute.md`). Use the table
  for segmentation of known customers; use the query below when the as-of date is not yesterday.
  **`is_app_user`, `app_user_type` and `app_purchase_mode` are also on `claude.order_customer`**,
  so standard users can split orders by app-user status directly: all three are **NULL on
  unidentified and non-person orders**, so filter `oc.is_app_user is true` and pair any "not an
  app user" read with `oc.customer_type = 'person'`.
- **The scan-as-app assumption, measured 2026-09-17:** 8.1% of customers who scanned in-store
  in the trailing 90 days had no native-app session in the window, versus 1.3% of customers
  who placed an app order (the Braze identification baseline). About 7,000 scanners are
  therefore counted as app users without the app being visible in Braze. Intentional; state it
  when the scan share drives the answer.
- **Pulse feed gaps blank the app-order half.** `order_source` comes from `pulse.orders`; when
  that feed stalls (2026-09-15 to 09-21) app orders read as unidentified in-store orders and only
  scans survive, so app-user counts and `app_purchase_mode` drift toward `scans_only` until the
  marts heal. Check `countif(pulse_order_id is not null)` by day before quoting a recent window.

**Canonical query** (one row per app user; the session CTE is descriptive and does not add rows):

```sql
with app_purchasers as (
select
oc.mapped_cust_id as mapped_cust_id
, countif(oc.order_source in ('iOS', 'Android')) as app_orders
, countif(oc.in_store_scan = 1) as in_store_scans
, max(oc.business_date) as last_app_purchase_date
from `marketing-data-442316`.claude.order_customer oc
where 1=1
and oc.business_date >= date_sub(current_date('America/Denver'), interval 12 month)
and oc.mapped_cust_id is not null
and oc.customer_type = 'person'
and oc.is_catering = false
and (oc.order_source in ('iOS', 'Android') or oc.in_store_scan = 1)
group by oc.mapped_cust_id
)
, app_sessions as (
select
safe_cast(s.external_user_id as int64) as mapped_cust_id
, count(distinct s.event_date) as session_days
, max(s.event_date) as last_session_date
from `marketing-data-442316`.braze.app_sessionstart s
where 1=1
and s.event_date >= date_sub(current_date('America/Denver'), interval 90 day)
and s.workspace = 'cafe_zupas'
and s.platform in ('ios', 'android')
and safe_cast(s.external_user_id as int64) is not null
group by 1
)
select
ap.mapped_cust_id as mapped_cust_id
, ap.app_orders as app_orders
, ap.in_store_scans as in_store_scans
, case
	when ap.app_orders > 0 and ap.in_store_scans > 0 then 'app_orders_and_scans'
	when ap.app_orders > 0 then 'app_orders_only'
	else 'scans_only'
	end as app_purchase_mode
, se.mapped_cust_id is not null as is_app_session_user
, case when se.mapped_cust_id is not null then 'purchase_and_session' else 'purchase_only' end as app_user_type
, coalesce(se.session_days, 0) as session_days
, ap.last_app_purchase_date as last_app_purchase_date
, se.last_session_date as last_session_date
from app_purchasers ap
	left join app_sessions se
	on se.mapped_cust_id = ap.mapped_cust_id
```

Headline: `count(*)` over that result is the app-user count. The join is a `left join` on purpose
(it was a `full outer join` under the 2026-09-18 text); the partition filters are constant
expressions on purpose (a value pulled from a CTE would not prune either table).
