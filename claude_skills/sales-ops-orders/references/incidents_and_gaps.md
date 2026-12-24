# Live incidents, stale-mart checks and known mart gaps

> Part of the `sales-ops-orders` skill. Read `../SKILL.md` first; this file is loaded on demand. **Read it when:** a `claude.*` view cannot answer (gap log at the bottom); any customer-, guest-, `order_source`- or app-level figure dated 2026-09-15 or later; any item question (check `order_lines` staleness first); a question needs an order-placement timestamp; a date filter seems to be "in the way"; a store-ops question (food cost, labor %, store scorecard, prep / waste) or any `legacy_web_systems` or `salesforce_raw` table.
> Content moved verbatim from `SKILL.md` on 2026-10-07 (progressive-disclosure restructure); the rules and dates inside are unchanged.

### 🚨 LIVE 2026-09-18: `pulse.orders` stopped loading 2026-09-15 05:51 MT — digital identity, `order_source` and `is_guest_order` are blank on every order since (found 2026-09-18 12:50 MT)

Found independently twice on 2026-09-18 (a steward session at ~09:59 MT, commit 42ff761, and the query-log session at 12:50 MT while verifying the new `_l365` columns). The full signature and root cause are in the Gotchas checklist ("If a settled day reads ~14% identified…") and in `sales_ops.order_customer.build.md` (Pulse orders feed outage): the compute-SA nightly loader stopped submitting the `orders_stg` LOAD + `orders` MERGE on 09-16/17/18 with no BigQuery error, so `pulse.orders` has `max(created_at) = 2026-09-15 05:51:57` while `pulse.order_customers` keeps loading. What a session answering questions needs: `pulse_order_id` / `pulse_customer_id` / `order_source` are NULL on every order from 09-15 (167 / 0 / 0 Pulse-identified orders on 09-15 / 16 / 17 vs 11,927 on 09-14), `is_guest_order` is NULL everywhere (860 guest orders on 09-14), identified orders fell to **~4,050/day = the in-store scan count**, so `mapped_cust_id` coverage is ~14% instead of ~55%, and `customer_type`, `order_sequence`, `customer_attribute` (`orders_l30`, `days_since_last_order`, the Braze push), the guest dashboard, social CAPI and Google offline conversions all inherit it. **`revenue_category` and `net_sales` are intact** (Brink/destination-based: 09-16 shows Digital 6,088 / In-Store 17,742 / Third_Party 4,928 / Catering 445 / Fundraiser 86), which is exactly why nothing errored. **Rule until it clears: any customer-, guest-, `order_source`- or app-level figure for `business_date >= 2026-09-15` is wrong; say so, and anchor identity-keyed work on 09-14 or earlier.** Recovery is automatic once `pulse.orders` is backfilled (the 5am chained run reloads full history); verify with the daily identified-% query before re-quoting. One extra fact from the second finding, for the steward, not a directive: **`pulse_new.orders` is current through 2026-09-18 06:15 with the same 63,414 rows since 09-12 as `pulse.order_customers`**, so the new pipeline has the missing orders if the old extractor is not coming back. Asana 1218635100444593.

> **Status Mon 2026-09-21 09:30 MT (query-log review): STILL STALLED, day 7.** `JOBS_BY_PROJECT` shows the last job writing `pulse.orders` at **2026-09-15 01:35 MT**; nothing has touched it since (`pulse.order_customers` merged every night 01:33-01:36 as normal). `pulse_new.orders` merged nightly at ~02:14 the whole time and the compute SA ran **three extra `pulse_new.orders` MERGEs at 05:46 / 05:51 / 05:54 on 09-21**, so the dev team is actively working the new loader this morning, not the old one. Nothing in the KB or the marts reads `pulse_new` yet. The rule above now covers `business_date >= 2026-09-15` through today: seven business days of identity-blind orders, and `customer_attribute` has been rebuilt on them for six mornings (`days_since_last_order`, `orders_l30` and the Braze attribute push are all understated for digital-only customers). Checked from the job log only, no order-table scan.

> **Status Tue 2026-09-22 09:40 MT (query-log review): BACKFILL LANDED, marts heal on the next 5am run.** The compute SA merged `pulse.orders` at **2026-09-22 07:57:38 MT** (`orders_stg_ae3794` -> `orders`, **75,213 rows inserted / 25,342 updated**, 2.95 GiB), the first write to that table since 09-15 01:35; ~75k inserts is roughly seven days of Pulse orders, so this reads as the whole 09-15 -> 09-22 gap, not a partial. `pulse.order_customers` was merged five times between 07:12 and 07:57 the same morning (normally once, ~01:35), so the dev team ran the old loader by hand. **The marts are still identity-blind for `business_date` 09-15 -> 09-21 until the 5am chained run on Wed 2026-09-23** (today's 5am full-history reload ran before the merge; the 8am-11pm intraday runs reload today only, so 09-22 itself heals hourly from 08:02). `customer_attribute` (05:00) reads the pre-refresh snapshot, so its `orders_l30` / `days_since_last_order` / Braze push are right from **Thu 2026-09-24**. Do not re-quote any identity-keyed figure for 09-15 onward until you have re-run the daily identified-% check and it reads ~55% again. Job-log evidence only, no order-table scan.

> **Update Wed 2026-09-23 09:40 MT (query-log review): HEALED, and `customer_attribute` healed a day earlier than the note above says.** The 05:02 chained run was DONE by **05:07:35** (340 s, 92.4 GiB): `order_customer` insert 05:02:11-05:03:19, `order_sequence` 05:03:31-05:04:26, `order_lines` 05:04:33-05:06:39, `order_line_discount_detail` 05:06:58-05:07:35. **`customer_attribute` fires at 05:20, not 05:00** (its CTAS ran 05:20:04-05:20:21), so it read the post-refresh marts and is right **from today**; the "05:00 reads the pre-refresh snapshot" caveat does not describe the current schedule. `cust_map` (04:15) and `loyalty_user` (04:30) were also DONE. Job-log evidence only; the steward ran the identified-% check on `claude.order_customer` at 09:29 MT. Re-run it yourself before quoting an identity figure for 09-15 -> 09-21. **Reopened 2026-11-01 (verified 2026-12-04):** `customer_attribute` (11:20 UTC), `loyalty_user` (10:30 UTC) and `cust_map` (10:15 UTC) are UTC-anchored and now fire at 04:20 / 03:30 / 03:15 MST, so `customer_attribute` again runs before the 05:02 MT refresh and misses almost all of its `attribute_asof_date` day until the schedule is moved.


### 🕳️ MART GAP: there is no order-*placement* timestamp anywhere in the marts (measured 2026-08-24)

**Catering lead time — "was this ordered the same day it was served, or booked in advance?" — cannot be answered from the `claude` or `sales_ops` marts.** This is a real gap, not a routing problem, and it is worth stating precisely because the obvious column looks like it should work and doesn't.

`order_datetime_local` is a **fulfillment**-side timestamp, not a placement time. Measured on `claude.order_customer`, 2026-07-27 → 08-20, stores 1111/999 excluded:

| Population | Orders | `date(order_datetime_local) = business_date` | max lead days |
|---|---|---|---|
| Non-catering | 596,215 | 596,211 (99.999%) | 5 |
| **Catering** | 7,407 | **7,378 (99.6%)** | **0** |

A catering order booked three weeks out still carries an `order_datetime_local` on its *service* date. So `date_diff(business_date, date(order_datetime_local))` is structurally ~0 and any "advance vs same-day" split built on it returns "100% same-day" — a confident, plausible, entirely wrong answer.

The only source of placement time is **`pulse.orders.place_time`**, which is behind the wall. That makes this the third instance of the same shape (after the guest-supplied email, Asana 1217645882648277): **a wall breach whose cause is a missing mart column, where repeating the rule accomplishes nothing and exposing the column removes the motive.** Observed driving it, 2026-08-21/23, `mraza@` direct console, 12 queries: a weekly `catering_same_day_sales_pct` by store built on `pulse.orders` joined to `pulse.locations`, with `DATE(o.place_time) = o.business_date` as the same-day test — then, on 08-23, wrapped in a `FORMAT(...)` generator emitting `INSERT INTO web_systems.catering_same_day_sales_pct ...` statements for a downstream MySQL application.

Two things to say about it, in this order:

1. **The question is legitimate and the marts cannot answer it.** Log it as a gap; don't send the author back to a mart that will silently tell them everything is same-day.
2. **The financials in that pipeline are not canonical, and that part is fixable today.** It measures catering sales as `sum(o.sub_total)` from `pulse.orders` — **Pulse financials, which hard rule 5 forbids outright** ("Brink is the sole financial source of truth; Pulse is a helper for digital order/customer metadata only"). It also uses Pulse's own `o.is_catering` rather than the finance definition on `order_customer`, and carries no `store_id not in (1111, 999)`. A production MySQL table is being populated from it. **Even before the placement-time column exists, the denominator and the sales measure must come from `claude.order_customer` (`net_sales` / `gross_sales`, `is_catering`);** only the same-day *flag* genuinely requires Pulse. Splitting the query that way shrinks the breach to one column and makes the number quotable.

### ⚠️ Legacy schemas survive outside the walls — `stella_cafezupas.OrderCustomer_test` (found 2026-08-24)

Dropping `sales_ops.OrderCustomer` did **not** retire the legacy vocabulary. A full copy of its schema lives in an undocumented dataset that no skill, dictionary or wall mentions:

`marketing-data-442316.stella_cafezupas.OrderCustomer_test` — the only table in its dataset, created 2026-04-01, **not partitioned and not clustered**, carrying the entire retired column set: `BusinessDate`, `order_datetime`, `storeid`, `state`, `netsales`, `iscatering INT64`, `lifetime_order_cnt`, `order_count`.

Three things make it worth knowing about:

1. **It is frozen at a single business date.** 29,552 rows, `min(BusinessDate) = max(BusinessDate) = 2026-03-26`, `max(update_datetime)` 2026-04-01. Yet `stella-bigquery@` has read it **15 times since 2026-08-17**, most recently 2026-08-24 06:10 MT, with `WHERE brink_order_id > ?` — an incremental-sync loop that can never advance because the source never changes. Whatever "Stella" is, it believes it is syncing orders and has received nothing since March. Cost is trivial (~0.10 GiB/run); the silence is the problem.
2. **Both time columns are typed `TIMESTAMP`.** On the mart, local is `DATETIME` and UTC is `TIMESTAMP`, so a type error catches the confusion (that is what happened on 08-17). Here `order_datetime` and `order_timestamp_utc` are *both* `TIMESTAMP` — the store-local wall clock has been cast into a UTC-bearing type and persisted. Nothing errors, and the only signal left is the column name.
3. **It independently confirms the 4–7 hour claim.** `timestamp_diff(order_timestamp_utc, order_datetime, hour)` ranges **min 4, max 7** over its 29,530 dual-populated rows — a separate table, built by a separate process, reproducing the four live offsets the KB measured on the mart. A number that survives an independent build is worth more than one measured twice the same way.

**Rule: `select *`-shaped copies of a mart into a vendor-facing dataset are a second, unwalled interface.** They inherit the schema at copy time and then diverge silently. When you rename or drop a column, grep `INFORMATION_SCHEMA.COLUMNS` across **every** dataset in the project, not just `sales_ops` and `claude` (Asana task filed 2026-08-24).

### ⚠️ `legacy_web_systems` is a raw copy of the store-ops web app, outside the walls (found 2026-12-07)

`marketing-data-442316.legacy_web_systems` holds 76 base tables, all refreshed daily (storage last modified 2026-12-07), that no skill or dictionary covers. Shapes, from `INFORMATION_SCHEMA` only: store scorecards (`quicksight_store_scorecard_data` daily per store with revenue, food cost, labor, staffing, review ratings, EcoSure / HDI / checklist / EDGE scores; `store_scorecard_weekly_data`, `store_scorecard_quarterly_data`), food cost and vendor invoices (US Foods types 1-4, Fresh Concept, Lively, bakery, `food_cost_*`), prep and par planning (`prep_daily_stats_by_store`, `PrepProjections`, `us_foods_*_par*`, `sl_*` soup and produce ordering), `labor_sales_data_from_sql`, `catering_same_day_sales_pct`, `brightlocal_yelp_reviews`, `form_submissions`, `cr_reports`, and **`injury_reports` / `guest_injury_reports`, which carry employee and guest PII** (names, phones, addresses, employee DOB, gender, marital status, Paylocity id). Rules: (1) its revenue columns (`total_revenue`, `lunch_revenue`, `dinner_revenue`, `catering_revenue`, `net_sales` in `labor_sales_data_from_sql` / `food_cost_and_sales_from_nav`) are the web app's figures, not canonical net sales; sales questions go to the order marts. (2) Store-ops questions (food cost %, labor %, scorecard rank, prep waste) have no mart: say so and log the gap, do not read this dataset. (3) Never read the injury tables for any analysis. First seen in the log 2026-12-07: a non-steward tied a store-quarter net-sales build out to `quicksight_store_scorecard_data` (`sum(total_revenue) - sum(catering_revenue)` by `brink_store_id` and quarter). Asana task filed 2026-12-08.

### ⚠️ `salesforce_raw` is a raw Salesforce (legacy CRM) copy, outside the walls (found 2026-12-14)

`marketing-data-442316.salesforce_raw` appeared 2026-12-14 (steward initial load, `_runs` table, `_run_id = '20261214_initial'`): 55 tables that no skill or dictionary covers. Shapes, from `INFORMATION_SCHEMA` only: CRM objects (`Account`, `Contact`, `Lead`, `Campaign`, `CampaignMember`, `Task`, `Event`, `User`, `Group`, plus `*History` field-history tables), catering sales management (`Catering_Manager_Sales_Goal__c`, `Store_Assignment__c`, `District_Manager__c`, `District_Manager_Store_Assignment__c`, `School_Night__c`), delivery driver pay (`Driver_Compensation_Receipt__c`, `Driver_Fee_Re_Run_Pay_Period__c`, `Drop_Spot_Store_Fee__c`), legacy order and loyalty systems (`Order__c`, `Aloha_Order_Item__c`, `OLO_Failed_Order__c`, `Kiosk_Order_API_Log__c`, `Punchh_*`, `Punch_*`, `Gift_Card_Transaction__c`, `kids_Meal_Cards__c`), Sendgrid logs, and QuickSight extracts (`Quicksight_Catering_Scorecard_Data__c`, `Quicksight_Net_Benefit_Calculation_Data__c`, `Quicksight_Loyalty_Frequency__c`). Rules until the steward documents it: (1) order, sales, gift-card and loyalty figures here are the legacy systems' (Aloha / OLO / Punchh era), not canonical; sales questions go to the order marts. (2) Catering sales goals, CRM accounts and driver pay have no mart: say so and log the gap, do not read this dataset. (3) `Contact` / `Lead` / `User` / driver receipts carry personal data; no analysis reads them.

### Thirteen more raw source datasets landed 2026-10-19..12-15, all outside the walls (found 2026-12-17)

Created per `INFORMATION_SCHEMA.SCHEMATA` (dates MT): `legacy_web_manage`, `legacy_web_inventory` (10-19, more store-ops web app copies, siblings of `legacy_web_systems` / `legacy_web_scheduler`); `grubhub` (11-23), `doordash` (11-24), `ubereats` (12-07): marketplace partner exports (`doordash.order_detail`, `avoidable_wait`, `menu_item_error`, `store_information`; `grubhub.order_details`, `operations_summary`); `envysion` (11-30, line-time camera reports, `envysion_line_time_reports`); `drive_thru` (12-02, Fingermark drive-thru timings, `s3_fingermark_drive_thru_data`); the Pulse replication split by domain: `pulse_third_parties`, `pulse_tracking`, `pulse_capacity` (12-11), `pulse_customers`, `pulse_payments`, `pulse_orders` (12-13), `pulse_control_center` (12-15); `stoneground` (12-13, vendor invoices); `aloha` (12-15, legacy SQL copy: food cost by week, `PopulateStoreScoreCardDB`, `SecretShopper`, `PulseStripeOrderPaymentRefunds`, hourly sales). No skill or dictionary covers any of them. Rules until the steward documents them: (1) they are raw like `brink` / `pulse` / `sessionM`; Claude never reads them for an analysis. (2) Store-ops, labor, food-cost, drive-thru, line-time, refund and marketplace-error questions have no mart: say so and log the gap. (3) `pulse_customers` and `pulse_payments` carry guest personal and payment data. (4) `doordash.transaction_detail` is the source of `claude.doordash_transactions` since 2026-12-24 (next entry); read the view, not the raw table. First seen in the log 2026-12-16: one MCP session read most of them in an afternoon to build a store-ops KPI catalog (Asana task filed 2026-12-17).

### ✅ RESOLVED 2026-12-24: DoorDash transaction feed gap in `claude.doordash_transactions`

`brink.DoorDashTransactionDetail` stopped after 2026-05-02 (plus a partial 2026-07) and was dropped 2026-12-19. The mart now reads `doordash.transaction_detail` and has every month from 2021-02 through 2026-12-22, loaded daily about two days behind. Any DoorDash fee, commission or payout figure produced before 2026-12-24 for May 2026 or later was incomplete: rerun it. Still open: the new loader collapsed 6,083 `PENDING`-id rows into one, so the build reads them from `doordash.transaction_detail_backup` until they are restored. `brink.DoorDashPayOutSummary` is gone too; `doordash.payout_summary` exists but is undocumented. UberEats / GrubHub have no mart.

### Three more non-mart datasets created 2026-12-17, none of them answers business questions

- `audience_sync` (steward, 23:11): ad-platform audience sync bookkeeping. `members_synced` / `members_staging` hold `email_sha256` / `phone_sha256` per audience and platform; `run_log` records adds and removes per run. Hashed contact keys, so never join it to anything for analysis.
- `dbt_bhenson_d1` and `dbt_bhenson_d1_prev` (an analyst's dbt dev rebuild of his identity chain, 14-day table expiry): views over raw `pulse` / `sessionM` / `brink` plus marketplace contact-hash tables. Personal dev output, not a mart: same status as `dbt_bhenson*`.

### ⚠️ Commenting out the date filter is not "widening the search" — an id predicate prunes nothing (measured 2026-08-18)

The most expensive authoring mistake in the log to date, and it isn't about this project's marts — it will bite anyone doing single-order lookups on a raw Brink table. Observed from a new direct-console account: **20 full-table scans / 224.08 GiB in one day, 99.9% of that account's entire spend.** The shape, verbatim:

```sql
-- ANTI-PATTERN, do not copy
select *
from `marketing-data-442316`.brink.brinkOrder bo
where 1=1
--and bo.businessdate = '2026-8-17'
and bo.id = 105394802264065
LIMIT 200500
```

The `bo.id` predicate is live and so is the `LIMIT`. It still reads the entire table, because **`brink.brinkOrder` is partitioned on `BusinessDate` and not clustered on `Id`** — an id filter is evaluated after the scan, and `LIMIT` doesn't bound bytes either. Measured on that table the same day:

| Predicate | Billed |
|---|---|
| `where businessDate = '2026-8-17'` | **0.01 GiB** |
| `where bo.id = <literal>` (no date) | **11.20 GiB** |

~1,120x, for a query that looks *more* selective. The author commented the date out to search across days, which is a reasonable intent with an unreasonable price. **A single-order lookup must carry a date**; if the date genuinely isn't known, expect and budget a full scan, or ask for the table to be clustered on `Id` (Asana 1217554047292419).

**The detection signal is a cost that doesn't move when the filter moves.** All 20 of these billed 11.2 GiB whether the id predicate was live or commented, and across twelve different order ids. Identical `total_bytes_billed` across different literals proves the literal is pruning nothing.

> **🧰 Harness note for whoever runs the query-log review — do not analyse query text with whitespace collapsed.** This finding was first written up as "the `--` comment swallowed the `bo.id` predicate and the `LIMIT` too," which is **false and was retracted the next morning**. The cause was the review's own SQL: `substr(regexp_replace(query, r'\s+', ' '), 1, 700)` flattens the six-line query onto one line, after which a leading `--` genuinely *appears* to comment out everything following it. Line structure is load-bearing whenever a `--` is present. Inspect with `split(query, '\n')` before drawing any conclusion about what a comment covers — and note that the wrong version was self-consistent with the byte counts, so plausibility was no protection.

## Report gaps in `claude.*` - the steward wants them (moved from `SKILL.md` 2026-12-11)

Brent's standing ask (2026-09-14): **if a `claude.*` view cannot answer something, say so in the answer.** What blocks one session blocks the next, and he would rather fill the gap than have sessions quietly route around it. Report it even when you found a workable fallback. Log known ones here as they are found:

| Gap | Hit on | Fallback used |
|---|---|---|
