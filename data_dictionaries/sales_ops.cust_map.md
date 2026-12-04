# Data Dictionary: `marketing-data-442316.sales_ops.cust_map`

> **Pulse type change 2026-09-23 (resolved).** `pulse.orders.is_catering`, `pulse.customers.is_catering` and `pulse.order_customers.is_loyalty_user` became INT64 (0/1) and some Pulse ids NUMERIC (`pulse.orders.customer_id` is INT64). The scheduled query was patched (`= 0` / `= 1`, `acct_id` cast to INT64 in all three tiers) and runs clean. `sql/sales_ops.cust_map.sql` matches the deployed text as of 2026-12-04 (whitespace-stripped md5 `9f3b735144bbd5370cad0cac2cff5296` on both sides). Because the build is `create or replace`, a failed run leaves the previous day's table in place.

**One row per distinct email.** Resolves an email address (the one a guest typed on a digital order, or the one on a Pulse account) to **one** Pulse customer id, `acct_id`. Steward-owned identity helper, **not a reporting table** — it exists to feed `sales_ops.order_sequence.mapped_cust_id` (see that dictionary for the five-branch coalesce that consumes it). Rewritten by the steward 2026-09-09 ("v2": three explicit tiers, single `acct_id`); the repo caught up with the deployed text 2026-09-23.

## Table facts

| Property | Value |
|---|---|
| Grain | 1 row per `email` (lower-trimmed) |
| Partitioned by | — (not partitioned; 1,937,393 rows on 2026-12-04) |
| Clustered by | `email`, `acct_id` |
| Refresh | Scheduled query, `create or replace`, daily **10:15 UTC** (03:15 MST / 04:15 MDT), before the 05:02 MT full-history refresh of the order marts that reads it. The config is UTC-anchored, so it moves an hour in Mountain time at each DST change; the order is safe in both. |
| Source build script | `sql/sales_ops.cust_map.sql` (verbatim deployed text, synced 2026-12-04) |
| Upstream | `pulse.orders`, `pulse.order_customers`, `pulse.customers` — **non-catering only** (`is_catering` filter on both `pulse.orders` and `pulse.customers`); catering identity is resolved separately in `order_sequence` (branch 1) |
| Access | `sales_ops` — steward only. Standard users never need it; its output reaches them through `claude.order_customer.mapped_cust_id` |

## Columns

| Column | Type | Description |
|---|---|---|
| `email` | STRING | `lower(trim(...))` of either a `pulse.order_customers.email` (order email) or a `pulse.customers.email` (account email). Join key from `order_customer.email`, `order_customer.acct_email` and `order_customer.sm_email` — `order_sequence` joins the table three times. System order emails (`%@guest.doordash.com`, `%@itsacheckmate.com`, `support@doordash.com`, `%outdoor%@cafezupas.com`) are excluded from the order-derived tiers; system account emails (`checkmate_user@cafezupas.com`, `%outdoor%@cafezupas.com`) are excluded from tiers 1 and 2. |
| `acct_id` | INTEGER | **The answer.** The one Pulse customer id this email resolves to: `coalesce(tier1, tier2, tier3)` below. Never NULL (rows with no resolution are dropped). |
| `acct_email` | STRING | The Pulse account email behind `acct_id` (from the winning tier; tier 3 looks the customer up in `pulse.customers`). NULL when the tier-3 customer has no account row. |
| `map_source` | STRING | Which tier won: `authenticated_order`, `account_email`, `order_max`. Use it to reason about mapping quality. |
| `auth_acct_id_count` | INTEGER | Tier 1 diagnostic: how many distinct accounts ever authenticated on an order carrying this email. >1 means the same address was typed on orders by more than one signed-in account. NULL when tier 1 did not fire. |
| `acct_by_email_id` | INTEGER | Tier 2 candidate (the account whose own email is this address), whether or not it won. |
| `order_max_cust_id` | INTEGER | Tier 3 candidate (`max(customer_id)` over the email's orders), whether or not it won. |
| `order_count` | INTEGER | Number of non-catering digital orders carrying this email. NULL for account-only emails. |
| `max_acct_id` | INTEGER | **Deprecated alias of `acct_id`** (identical value). Kept until nothing downstream reads it; `order_sequence` has read `acct_id` since 2026-09-09. |
| `final_acct_id` | INTEGER | **Deprecated alias of `acct_id`** (identical value). Same status as `max_acct_id`. |

## How it is built (deployed text, `sql/sales_ops.cust_map.sql`)

Three tiers, first non-null wins, per `email`:

1. **`authenticated_order`** — an account that was **signed in** (`is_loyalty_user`) on an order carrying this email, non-system account only. Tiebreak: an order whose account email equals the order email first, then the latest order, then the highest customer id. This is the tier the 2026-09-09 rewrite added, so a guest checkout lands on the account the same person later (or earlier) signed in with, even when that account's `pulse.customers.email` is a different address.
2. **`account_email`** — a `pulse.customers` row whose own email is this address (live row preferred, then highest id), whether or not it ever ordered.
3. **`order_max`** — the highest `customer_id` on the email's orders. Guest-only emails end here, where Pulse mints a new customer id per guest order, so this tier is a heuristic and can move as new guest orders arrive.

The email universe is the union of every non-system order email and every non-system account email; a row is kept only when some tier resolved.

## Gotchas

- **Steward table.** Do not query it to answer business questions; read identity off `claude.order_customer` (`mapped_cust_id`, `customer_type`) instead.
- **Non-catering only by construction.** A catering account's email will not appear unless it also placed non-catering orders. `order_sequence` handles catering identity before it consults this table.
- **`map_source = 'order_max'` is a heuristic** ("highest id ever seen with this address"), chosen by the steward for guest checkouts (see `design/crm_identity_hygiene_plan.md`). It is not a merge decision.
- **Deployed vs proposed text differ by one tiebreak.** `sql/analysis/sales_ops.cust_map_v2_proposed.sql` (untracked working file) orders tier 1 by `created_at desc` only; production adds `o.acct_email = o.email desc` in front. Production is canonical.
- **Timing.** 10:15 UTC build (03:15 MST / 04:15 MDT), consumed by the 05:02 MT full refresh of the order marts. A same-day intraday run of the marts uses the map as of that build.
- **Type fragility (2026-09-23).** Raw Pulse booleans are INT64 and some Pulse ids NUMERIC; the build compares to 0/1 and casts ids to INT64.
