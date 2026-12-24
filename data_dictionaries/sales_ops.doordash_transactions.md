# Data Dictionary: `marketing-data-442316.sales_ops.doordash_transactions`

**What DoorDash charged and paid us, per order and per fee.** One row per row of DoorDash's merchant
transaction report (`doordash.transaction_detail`), mapped to Brink store ids and, from 2024-09, to
the Pulse and Brink order. Exposed to standard users as the pass-through view
`claude.doordash_transactions` ([`sql/claude.doordash_transactions.sql`](../sql/claude.doordash_transactions.sql)).

> **Source changed 2026-12-24.** `brink.DoorDashTransactionDetail` stopped in 2026-05 and was dropped
> 2026-12-19. The replacement, `doordash.transaction_detail`, loads daily (~15:03 UTC) and filled the
> 2026-05-03 onward gap. Data runs about two days behind: check `max(transaction_date)` before answering.
>
> **Dependency:** the new loader merges on `doordash_transaction_id` and collapsed 6,083 rows holding the
> placeholder `PENDING` (2021-07 to 2024-07, $111K net payout, mostly August 2023) into one. The build reads
> them from `doordash.transaction_detail_backup` and fails if that table is dropped before they are restored.

- **Grain:** one source transaction row. 4,925,035 rows, 2021-02-20 to 2026-12-22, 94 stores (built
  2026-12-24). No single-column key: `doordash_transaction_id` is NULL on 4,988 rows and `PENDING` on 6,083,
  and `transaction_id` repeats across types for one order.
- **Partition:** `transaction_date` (local). Cluster: `store_id`, `transaction_type`.
- **Build:** [`sql/sales_ops.doordash_transactions.sql`](../sql/sales_ops.doordash_transactions.sql),
  scheduled query `sales_ops doordash_transactions`, `every day 15:30` UTC (08:30 MST / 09:30 MDT), after
  the source load. Full rebuild, ~6 GB a run. Built 2026-12-16 (steward request, D-072).

## Columns

| Column | Type | Notes |
|---|---|---|
| `transaction_date` | DATE | Local transaction date. **Partition, filter it** |
| `transaction_timestamp_local`, `transaction_timestamp_utc` | DATETIME, TIMESTAMP | |
| `store_id` | INTEGER | Brink store id, via `brink.DoorDashBrinkStoreMapping`; stores with no Brink id there (189, 191, 192, 196, 197, 198, 199) are filled from their linked orders |
| `doordash_store_id`, `doordash_store_name` | INTEGER, STRING | DoorDash's store |
| `transaction_type` | STRING | `DELIVERY`, `ERROR_CHARGE`, `ADJUSTMENT`, `AD_FEE` (2024-07-06 to 2025-04-10), `STORE_PAYMENT_AD_FEE` (2021-10 to 2024-07-09), `STORE_PAYMENT_*_FREE_TRIAL` |
| `transaction_category` | STRING | `order`, `ad_fee`, `error_charge`, `adjustment`, `free_trial_credit` |
| `final_order_status` | STRING | `Delivered`, `Picked Up`, `Cancelled <reason>` |
| `is_cancelled` | BOOLEAN | Status starts with `Cancelled` |
| `is_ad_fee_cutover_duplicate` | BOOLEAN | The `STORE_PAYMENT_AD_FEE` copy of an ad fee also recorded as `AD_FEE` (4 rows in 2023; the 667 from the 2024-07 rename are single rows in the new source). Exclude |
| `doordash_order_id` | STRING | Upper-cased (source mixes cases across types) |
| `transaction_id`, `doordash_transaction_id` | INTEGER, STRING | Source ids |
| `pulse_order_id` | INTEGER | From `MerchantDeliveryId`. Populated from ~2024-09; earlier ids are another system's UUIDs |
| `brink_order_id`, `business_date` | INTEGER, DATE | The Brink order, through `order_customer.pulse_order_id`. 98-100% of 2025-26 orders |
| `description` | STRING | Error item text, ad-fee order reference |
| `subtotal` | NUMERIC | **Food subtotal, `DELIVERY` rows only** (NULL elsewhere: the source Subtotal holds fee amounts on other types) |
| `tax_subtotal`, `commission`, `commission_tax`, `marketing_fee` | NUMERIC | `marketing_fee` is the per-order promo / ad charge on `DELIVERY` rows |
| `merchant_funded_discount`, `doordash_funded_discount` | NUMERIC | Promotion funding |
| `tax_remitted_by_doordash`, `subtotal_for_tax` | NUMERIC | Marketplace-facilitator tax DoorDash remits |
| `consumer_delivery_fee`, `consumer_service_fee`, `consumer_small_order_fee`, `consumer_legislative_fee`, `consumer_tip` | NUMERIC | What the guest paid DoorDash; not our revenue |
| `tips`, `credit`, `debit` | NUMERIC | `tips` is 0 on every row since 2025 |
| `net_payout` | NUMERIC | `credit - debit`: what the row added to or took from our payout |
| `payout_date`, `payout_id` | DATE, INTEGER | Populated for 2021-22 and from late 2024; mostly NULL in 2023-24 and on the last few weeks. Not tested as a payout tie-out |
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
- **Seven newer stores (189, 191, 192, 196, 197, 198, 199)** have no Brink id in DoorDash's mapping; filled from their orders.
  A new store that is missing from the mapping AND has no linked orders shows `store_id` NULL.
- **Coverage check before any answer:** `select max(transaction_date) from claude.doordash_transactions`
  and the count by week; the feed has stopped silently before.
