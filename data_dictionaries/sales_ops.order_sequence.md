# Data Dictionary: `marketing-data-442316.sales_ops.order_sequence`

> # 🔁 Redefined 2026-09-08 — this table now OWNS customer identity
>
> With the 2026-09-08 16:16 MT rebuild, `mapped_cust_id`, `mapped_email`, `mapped_email_domain` and `customer_type` **left `sales_ops.order_customer` and are computed here**, and `mapped_cust_id` itself changed definition: it is no longer `coalesce(pulse_customer_id, sm_external_user_id)` but a coalesce (seven branches on 2026-09-08, **five since 2026-09-09**) that routes each order through the new `sales_ops.cust_map` email→account table (see Columns). Anything keyed on the old `mapped_cust_id` (`customer_attribute`, Braze external ids, cohorts saved before 2026-09-08) will re-key for some customers. Rebuilt in full on every run of the chained query `sql/sales_ops.order_marts.sql`, so history is always on the newest definition. Now **12 columns** (the four provenance columns were added 2026-10-23; the "exactly six columns" note below is from 2026-07-29).

**One row per order that has a `mapped_cust_id`.** Customer order sequencing and recency. Split out of `sales_ops.order_customer` on 2026-07-24 so the window functions are computed over **full history on every run** instead of being scoped to the reload window.

Use this table for anything involving *where an order sits in a customer's history*: first-time vs repeat, order frequency, recency gaps, lifetime order counts, cohorts.

## Table facts

| Property | Value |
|---|---|
| Grain | 1 row per `brink_order_id`, for every order with a non-null `mapped_cust_id` (all customer types) |
| Row count | ~12.3M rows (2026-12-04), earliest `business_date` **2023-03-06** (see Gotchas) |
| Partitioned by | `business_date` (DAY) — **always filter on it** |
| Clustered by | `brink_order_id`, `mapped_cust_id` |
| Refresh | `create or replace` in full on **every run** of the chained order-marts scheduled query (statement 2, right after `order_customer` commits), hourly at :02, 5am full refresh, 8am–11pm intraday, hours 0–4 / 6–7 skip. The hour is Denver wall clock, so 05:02 does not move at DST. Since 2026-09-08 also reads `sales_ops.cust_map` (rebuilt daily 10:15 UTC = 03:15 MST / 04:15 MDT, always before the 05:02 run) and `pulse.customers`. Cost measured 2026-07-24: ~420 MB scanned, ~97 slot-seconds per run (pre-rework). |
| Source build script | `sql/sales_ops.order_marts.sql` (statement 2, after the `order_customer` transaction) |
| Upstream | `sales_ops.order_customer`, `sales_ops.cust_map` (2026-09-08), `pulse.customers` (2026-09-08, for `mapped_email` / `customer_type`), `pulse.order_customers` (2026-10-22, provenance timestamps, deduped per `order_id`) |

## Columns

| Column | Type | Description |
|---|---|---|
| `brink_order_id` | INTEGER | Join key to `order_customer` and `order_lines`. |
| `business_date` | DATE | Copied from `order_customer` (partition column). |
| `mapped_cust_id` | INTEGER | Canonical customer key. Never NULL in this table. **Redefined 2026-09-09 18:02 MT** (deployed in the scheduled query then; the repo caught up 2026-09-23) as the first non-null of, in order (all flags from `order_customer`; `m` = `cust_map` joined on the ORDER `email`, `ma` = `cust_map` joined on the account's `acct_email`, `ms` = `cust_map` joined on `sm_email`; every branch reads `cust_map.acct_id`): (1) `coalesce(pulse_customer_id, sm_external_user_id)` when `is_catering` — catering accounts are their own identity population; (2) `m.acct_id` when `is_sys_order_email = 0 and email is not null` — the person by the email typed on the order, whether guest, authenticated or on a system account; (3) `ma.acct_id` when `is_sys_acct_email = 0 and acct_email is not null` — order email is a system address or missing, so the person by the signed-in account's own email (kiosk / operator loyalty scans); (4) `coalesce(ms.acct_id, sm_external_user_id)` when `sm_email is not null` — no usable Pulse email anywhere, SessionM identity; (5) `pulse_customer_id` when both order and account emails are system addresses — pure system identities (kiosk terminal, checkmate). Orders resolving to NULL (third-party aggregator orders with a `guest.doordash.com` / `itsacheckmate.com` order email and no loyalty scan, most notably) have **no row here**. The 2026-09-08 seven-branch version (which read `max_acct_id` / `final_acct_id` and keyed a guest branch on `is_guest_order`) ran for 25 hours only, 2026-09-08 17:02 to 2026-09-09 17:02. Steward intent per branch is in the inline comments of `sql/sales_ops.order_marts.sql`; the measured shift vs the pre-09-08 definition is not written up. |
| `mapped_email` | STRING | **Moved here 2026-09-08.** `lower(coalesce(pulse.customers.email for mapped_cust_id, order_customer.email))`. Canonical when the mapped customer has an account email; otherwise the user-typed order email (same caveat as the 2026-08-24 note in the `order_customer` dictionary). |
| `mapped_email_domain` | STRING | **Moved here 2026-09-08.** `split(mapped_email, '@')[safe_offset(1)]`. |
| `mapped_cust_id_source_system` | STRING | **New 2026-10-23.** Which branch of the `mapped_cust_id` coalesce won, named by the source table: `pulse.orders` (catering account, or pure system identity), `pulse.order_customers` (the order email via `cust_map`), `pulse.customers` (the signed-in account's own email via `cust_map`), `sessionM` (SessionM email, or a catering order with only a SessionM id). The `case` mirrors the coalesce `when` for `when`; edit both together. Measured 2026-10-23 over all 11,672,465 rows: 4,605,572 / 3,904,326 / 3,162,561 / 6 (`pulse.order_customers` / `pulse.orders` / `sessionM` / `pulse.customers`), **0 NULL**. All customer types; filter `person` yourself. |
| `mapped_cust_id_source_updated_at` | TIMESTAMP | **New 2026-10-23.** `updated_at` of the source row (`pulse.order_customers` or `pulse.customers`); `order_timestamp_utc` for `pulse.orders` / `sessionM`, which carry no `updated_at` here. Pulse `updated_at` is UTC (verified 2026-10-22: `order_customers.created_at` sits a median 15 min before `order_timestamp_utc`). A value well after the order means Pulse rewrote the row, e.g. on an account merge. |
| `mapped_email_source_system` | STRING | **New 2026-10-23.** `pulse.customers` when the mapped customer has an account email (it then wins), else `pulse.order_customers` (the order email); NULL when `mapped_email` is NULL. 11,563,250 / 107,385 / 1,830 NULL on 2026-10-23. |
| `mapped_email_source_updated_at` | TIMESTAMP | **New 2026-10-23.** `updated_at` of the row named by `mapped_email_source_system`, UTC. `pulse.order_customers` is deduped to one row per `order_id` (latest `updated_at`) before the join. |
| `customer_type` | STRING | **Computed here since 2026-09-08** (was copied from `order_customer`) from `coalesce(pulse.customers.email, order email)`: `kiosk` = `%outdoor%@cafezupas.com`; `aggregator` = `%ezcater%@zupas.com` or `checkmate_user@cafezupas.com`; `internal` = `@cafezupas.com`, `@tkxel.com`, `@tkxel.io`; else `person`. **`%doordash.com` and `%itsacheckmate.com` no longer classify as `aggregator`** — those orders are gated out of `mapped_cust_id` upstream by `is_sys_order_email` and mostly never reach this table. Order-level, so it can vary across one customer's rows. **Added 2026-07-27** so callers can filter here instead of joining back. |
| `customer_order_count` | INTEGER | Sequential order number for this customer, 1 = first order. Ordered by `order_datetime_local`, tie-broken by `brink_order_id`. Computed across **all** the customer's orders, not just person ones. **Renamed from `order_count`.** |
| `days_since_prev_order` | INTEGER | Days between this order's `business_date` and the customer's previous order (any type). NULL on the first order. |

### 🛑 `lifetime_customer_order_count` was DROPPED 2026-07-29 — breaking change

The column **no longer exists**. Any query referencing it now fails with
`Unrecognized name: lifetime_customer_order_count`. On 2026-07-29 the schema was six columns (12 today, see Columns):
`brink_order_id`, `business_date`, `mapped_cust_id`, `customer_type`, `customer_order_count`,
`days_since_prev_order`.

**Replacement: `sales_ops.customer_attribute.lifetime_order_count`** — one row per customer, so
no window-function caveats and no need to filter `customer_type`. Dropped deliberately so there
is one unambiguous source for lifetime orders.

**The two are NOT the same number — don't swap one for the other blindly:**

| | `order_sequence` (dropped) | `customer_attribute.lifetime_order_count` |
|---|---|---|
| Customer types | **All** | **`person` only** |
| Store 1111 | Included then; excluded at build today (with 999) | **Excluded** |
| Freshness | Current (rebuilt every run) | **As of yesterday** (`attribute_asof_date`) |
| History floor | 2023-03-06 | 2023-03-06 (same in practice) |
| Mixed-id distortion | Yes — million-scale on person rows | No — computed on person orders only |

Measured agreement 2026-07-29: **1,374,231 of 1,376,394 shared customers match (99.84%)**.
2,163 differ (0.16%), mostly the one-day freshness gap plus store 1111 and mixed-type ids.
**1,434 non-person ids have no lifetime count anywhere now** — if you genuinely need an
aggregator's or kiosk's order count, aggregate `order_customer` directly.

The `customer_attribute` figure is the more correct one. That's the point of the change.

## Survivorship: which source wins (precedence rules, 2026-10-23)

Per order, the first row whose condition holds wins. The build is `sql/sales_ops.order_marts.sql`, order_sequence section: the `mapped_cust_id` coalesce and the `mapped_cust_id_source_system` case must list these in the same order. Counts are orders over full history, measured 2026-10-23 (11,672,465 rows, all customer types).

**`mapped_cust_id`**
| # | Condition | Value taken | `_source_system` | `_source_updated_at` | Orders |
|---|---|---|---|---|---|
| 1 | catering order with a Pulse account | `pulse_customer_id` | `pulse.orders` | order time | in row 5 total |
| 2 | catering order, SessionM id only | `sm_external_user_id` | `sessionM` | order time | in row 4 total |
| 3 | usable order email (not a system email) found in `cust_map` | `cust_map.acct_id` for the order email | `pulse.order_customers` | `pulse.order_customers.updated_at` | 4,605,572 |
| 4 | else the signed-in account's own email found in `cust_map` | `cust_map.acct_id` for the account email | `pulse.customers` | `pulse.customers.updated_at` | 6 |
| 5 | else a SessionM email | `cust_map.acct_id` for it, else `sm_external_user_id` | `sessionM` | order time | 3,162,561 (rows 2 + 5) |
| 6 | else order and account email are both system emails (kiosk, checkmate) | `pulse_customer_id` | `pulse.orders` | order time | 3,904,326 (rows 1 + 6) |

Why this order: catering accounts are their own identity population, so they never merge into a person by email. The email on the order is the steward's "person" rule (D-016). The account's own email covers kiosk and operator loyalty scans whose order email is a system address. SessionM is the last real identity, and system ids are a placeholder, not a person.

**`mapped_email`**
| # | Condition | Value taken | `_source_system` | Orders |
|---|---|---|---|---|
| 1 | the mapped id has a `pulse.customers` email | that account email | `pulse.customers` | 11,563,250 |
| 2 | else | the email typed on the order | `pulse.order_customers` | 107,385 |
| - | neither | NULL | NULL | 1,830 |

**Customer level (`customer_attribute`)**: `mapped_cust_id` provenance comes from the customer's latest order, and `mapped_email` and its provenance come from the latest order that has an email. A customer's history can mix sources; the row shows the current one.

**Guard**: the last statement of `order_marts` asserts that no mapped order lacks provenance, so a new coalesce branch without a matching label fails the run. It runs after every mart has committed, so a failure blocks nothing.

## Scope

**Every order with a `mapped_cust_id`, outside the test stores.** Build filters: `store_id not in (1111, 999)` and `mapped_cust_id is not null`. There is no `customer_type` restriction. `customer_type` is carried as a column so the caller filters.

> ### ⚠️ The build script's comment contradicts the build script's code
>
> The header comment above `order_sequence` (in `sql/sales_ops.order_customer.sql` on 2026-07-29, now at
> `sql/sales_ops.order_marts.sql` lines ~424-426, still present 2026-12-04) reads *"Restricted to `customer_type = 'person'`: kiosk
> terminals, internal accounts and the third-party aggregator id are not people and would
> poison sequence/lifetime counts."*
>
> **That comment is stale and describes behaviour that was deliberately reverted on
> 2026-07-27.** The SQL beneath it filters only `mapped_cust_id is not null`. **This table is
> NOT person-only.** Verified 2026-07-29:
>
> | `customer_type` | Rows | Ids | Max `customer_order_count` |
> |---|---|---|---|
> | `person` | 7,203,474 | 1,376,995 | **2,495,891** |
> | `aggregator` | 2,517,397 | 10 | 2,494,804 |
> | `kiosk` | 785,655 | 49 | 48,014 |
> | `internal` | 23,690 | 911 | 569,938 |
>
> Note the 2,494,884 on **`person`** rows — that's the mixed-id problem below. Trusting the
> comment means skipping the mandatory `customer_type = 'person'` filter *and* believing the
> lifetime counts are per-person. Both are wrong. Fix the comment (Asana task logged).

Steward decision 2026-07-27, replacing an earlier person-only build: don't bake compensation for upstream bad data into the mart. The previous person filter plus a customer-level guard existed to work around pulse's missing customer record for id `19192`; that belongs in the dev fix, not in the sequencing table.

### The unfiltered scope is intentional — it is a data-source canary (reaffirmed 2026-07-29)

The non-person ids in this table are a **symptom of `pulse.customers` not being maintained
correctly upstream**; the ETL team is still working on it. The steward is deliberately leaving
the table unfiltered so that breakage stays **visible as an ongoing check on source accuracy.**

**Do not "fix" this by adding a `customer_type` filter to the build.** Filtering here would hide
the upstream defect and destroy the signal that tells us when it's resolved. The non-person id
counts shrinking on their own *is* the measurement — expect the ~10 aggregator ids and their
2.5M-row footprint to fall away once the ETL fix lands.

Current canary reading (2026-07-29, `business_date >= 2023-01-01`):

| `customer_type` | Rows | Ids |
|---|---|---|
| `person` | 7,203,474 | 1,376,995 |
| `aggregator` | 2,517,397 | 10 |
| `kiosk` | 785,655 | 49 |
| `internal` | 23,690 | 911 |

This is why the caller-side `customer_type = 'person'` filter is mandatory and permanent, not a
temporary workaround.

> ### ⚠️ Read this before using the lifetime columns
>
> The window functions run over **all** of a customer's orders regardless of type. For non-person ids the numbers are enormous and meaningless — `19192` carries a `lifetime_customer_order_count` around **2.48 million**.
>
> Filtering `customer_type = 'person'` afterwards **selects rows but does not renumber them.** A mixed id (one that has both person and aggregator orders) still shows million-scale `customer_order_count` and `lifetime_customer_order_count` values on its person rows. In June 2026 that affects 30 ids.
>
> So: filter `customer_type = 'person'` for customer metrics — that rule is unchanged and still required — but treat sequence and lifetime values on mixed ids as unreliable. If you need true per-person sequencing for a mixed id, recompute the window over its person orders only.

Consequence: **this table does not cover every order.** Roughly 43-47% of orders (43% in 2026-11-27 to 12-03) have no identified customer and so have no row here. Never compute sales or order totals from this table, drive from `order_customer` and use this one as the enrichment.

## Join pattern

```sql
select
oc.business_date
, count(*) as orders
, countif(os.customer_type = 'person' and os.customer_order_count = 1) as first_time_orders
from `marketing-data-442316`.sales_ops.order_customer oc
	left join `marketing-data-442316`.sales_ops.order_sequence os
	on os.brink_order_id = oc.brink_order_id
	and os.business_date = oc.business_date
	and os.business_date between @start and @end   -- partition-prune BOTH tables, inside the join so it stays a left join
where 1=1
and oc.business_date between @start and @end
and oc.store_id not in (1111, 999)
group by 1
order by 1
```

Join on **both** `brink_order_id` and `business_date` so the optimizer can prune the sequence table's partitions too.

## Gotchas

- **History starts 2023-03-06**, not 2018-08-07 like `order_customer`. That is the earliest order with an identified customer, so pre-2023 orders have no sequence row at all. A `customer_order_count = 1` therefore means "first order since March 2023", not necessarily first-ever. Don't present it as a true first-order flag for long-horizon cohort work without saying so.
- **A missing row is not an error** — it means the order had no `mapped_cust_id`. Use `left join` and treat NULL as unidentified; an inner join silently drops ~47% of orders.
- **Stores 1111 and 999 are excluded at build** (`store_id not in (1111, 999)`), so test-store orders have no row here and do not count in `customer_order_count` / `days_since_prev_order` (verified 2026-11-27 to 12-03: 156 store-1111 orders in `order_customer`, 0 sequence rows).
- Sequence ordering uses `order_datetime_local` (store-local). For catering and advance orders that closed on a later day, it falls back to `promise_time`, so sequence order can differ slightly from `business_date` order.
- Rebuilt in full every run, so values are stable and consistent across the whole table at any point in time — but they **can change between runs** if a backfill inserts an order into the middle of a customer's history. Don't cache sequence numbers in downstream saved results.
- **`lifetime_customer_order_count` no longer exists** (dropped 2026-07-29). Use `sales_ops.customer_attribute.lifetime_order_count` — see the breaking-change note above for how the two differ.
- **No pre-filtering as of 2026-07-27.** Earlier versions of this table were restricted to `customer_type = 'person'` plus a customer-level guard. Both were removed deliberately. Any saved query that assumed the table was already person-only now needs an explicit `customer_type = 'person'`.
- The `order_customer` pulse fan-out defect put one duplicate `brink_order_id` in this table. Fixed in the build script 2026-07-27; clears on the next full rebuild.
