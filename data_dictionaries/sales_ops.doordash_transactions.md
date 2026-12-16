# Data Dictionary: `marketing-data-442316.sales_ops.doordash_transactions`

**What DoorDash charged and paid us, per order and per fee.** One row per row of DoorDash's merchant
transaction report (`brink.DoorDashTransactionDetail`), mapped to Brink store ids and, from 2024-09, to
the Pulse and Brink order. Exposed to standard users as the pass-through view
`claude.doordash_transactions` ([`sql/claude.doordash_transactions.sql`](../sql/claude.doordash_transactions.sql)).

> **⚠️ Source feed broken (found 2026-12-16).** The raw table is complete only through **2026-05-02**,
> holds 2026-07-20..07-28, and has nothing after 2026-07-29. `brink.DoorDashPayOutSummary` has the same
> gaps. Any question touching 2026-05-03 or later cannot be answered from this table; say so and give the
> last complete date. The mart rebuilds daily and fills in once the loader is fixed (task on the board).

- **Grain:** one source transaction row. 4,246,165 rows, 2021-02-20 to 2026-07-29, 88 stores (built
  2026-12-16). No single-column key: `transaction_id` repeats across types for one order and
  `doordash_transaction_id` is NULL on 4,988 rows.
- **Partition:** `transaction_date` (local). Cluster: `store_id`, `transaction_type`.
- **Build:** [`sql/sales_ops.doordash_transactions.sql`](../sql/sales_ops.doordash_transactions.sql),
  scheduled query `sales_ops doordash_transactions`, `every day 14:25` UTC (07:25 MST / 08:25 MDT), after
  the order-mart reload. Full rebuild, ~2 GB a run. Built 2026-12-16 (steward request, D-072).

## Columns

| Column | Type | Notes |
|---|---|---|
| `transaction_date` | DATE | Local transaction date. **Partition, filter it** |
| `transaction_timestamp_local`, `transaction_timestamp_utc` | DATETIME, TIMESTAMP | |
| `store_id` | INTEGER | Brink store id, via `brink.DoorDashBrinkStoreMapping`; Fort Apache Rd (DoorDash 41418705, mapping NULL) filled as 189 from its orders |
| `doordash_store_id`, `doordash_store_name` | INTEGER, STRING | DoorDash's store |
| `transaction_type` | STRING | `DELIVERY`, `ERROR_CHARGE`, `ADJUSTMENT`, `AD_FEE` (2024-07-06 to 2025-04-10), `STORE_PAYMENT_AD_FEE` (2021-10 to 2024-07-09), `STORE_PAYMENT_*_FREE_TRIAL` |
| `transaction_category` | STRING | `order`, `ad_fee`, `error_charge`, `adjustment`, `free_trial_credit` |
| `final_order_status` | STRING | `Delivered`, `Picked Up`, `Cancelled <reason>` |
| `is_cancelled` | BOOLEAN | Status starts with `Cancelled` |
| `is_ad_fee_cutover_duplicate` | BOOLEAN | The `STORE_PAYMENT_AD_FEE` copy of an ad fee also recorded as `AD_FEE` (671 rows: 667 in the 2024-07-06..07-09 rename, ~$3,459, plus 4 in 2023). Exclude |
| `doordash_order_id` | STRING | Upper-cased (source mixes cases across types) |
| `transaction_id`, `doordash_transaction_id` | INTEGER, STRING | Source ids |
| `pulse_order_id` | INTEGER | From `MerchantDeliveryId`. Populated from ~2024-09; earlier ids are another system's UUIDs |
| `brink_order_id`, `business_date` | INTEGER, DATE | The Brink order, through `order_customer.pulse_order_id`. 98-100% of 2025-26 orders |
| `description` | STRING | Error item text, ad-fee order reference |
| `subtotal` | FLOAT | **Food subtotal, `DELIVERY` rows only** (NULL elsewhere: the source Subtotal holds fee amounts on other types) |
| `tax_subtotal`, `commission`, `commission_tax`, `marketing_fee` | FLOAT | `marketing_fee` is the per-order promo / ad charge on `DELIVERY` rows |
| `merchant_funded_discount`, `doordash_funded_discount` | FLOAT | Promotion funding |
| `tax_remitted_by_doordash`, `subtotal_for_tax` | FLOAT | Marketplace-facilitator tax DoorDash remits |
| `consumer_delivery_fee`, `consumer_service_fee`, `consumer_small_order_fee`, `consumer_legislative_fee`, `consumer_tip` | FLOAT | What the guest paid DoorDash; not our revenue |
| `tips`, `credit`, `debit` | FLOAT | `tips` is 0 on every row since 2025 |
| `net_payout` | FLOAT | `credit - debit`: what the row added to or took from our payout |
| `payout_date`, `payout_id` | DATE, INTEGER | Mostly NULL after 2023-03; do not use to tie to payouts |
| `built_at` | TIMESTAMP | Run stamp |

## Gotchas

- **Never sum `subtotal` across types in the raw table.** It is already restricted to `DELIVERY` here;
  when someone quotes a raw-Brink figure, check they did the same.
- **Net payout is close, not exact.** Summed over each payout's local-date window, `net_payout` reached
  98.7% of `DoorDashPayOutSummary.NetPayout` for October 2025 payouts (51% of payouts within $1). Use it for
  commission, fee and error-charge analysis, not as a bank ledger.
- **Ad fees moved twice.** Separate `STORE_PAYMENT_AD_FEE` rows (to 2024-07-09), then `AD_FEE` rows (to
  2025-04-10), then no separate ad rows at all; `marketing_fee` on `DELIVERY` rows runs through every year.
  Ad-fee rows repeat the charge in their own `marketing_fee` field, so total marketing + ad cost is
  `sum(if(transaction_category = 'ad_fee', debit - credit, 0)) + sum(if(transaction_category = 'order', marketing_fee, 0))`,
  with `is_ad_fee_cutover_duplicate` excluded. Summing `marketing_fee` over all rows double counts.
- **`subtotal` is DoorDash's number, not Brink's.** In 2026 (349,427 of 349,729 orders linked) DELIVERY
  subtotal was $9.62M against $9.63M Brink `gross_sales` on the linked orders. For POS-vs-portal work
  compare at order level on `brink_order_id`; do not swap one for the other in sales reporting (Brink stays
  the sales source).
- **Cancelled-but-paid orders carry money.** `Cancelled Paid` and some other cancellations have a subtotal
  and a payout. Filter `is_cancelled` only when the question is about completed orders.
- **Store 189 (Fort Apache Rd)** has a NULL Brink id in DoorDash's mapping; filled from its orders.
  A new store that is missing from the mapping AND has no linked orders shows `store_id` NULL.
- **Coverage check before any answer:** `select max(transaction_date) from claude.doordash_transactions`
  and the count by week; see the warning at the top.
