# Data Dictionary: `marketing-data-442316.claude.order_payment_tender`

**One row per `brink_order_id`** — same grain and population as `claude.order_customer`
(rolling 3-year window, `store_id not in (1111, 999)`).

**Since 2026-10-05 the view is a thin wrapper** (`select * ... where business_date >= 3-year
window`) over the table **`sales_ops.order_payment_tender`**, rebuilt by a **daily scheduled
`create or replace table`** (07:00 MT; `scheduled_query_*` jobs), partitioned by
`business_date`, clustered by `store_id, primary_tender`. The table reads the raw payment
tables (`pulse.order_payments`, `pulse.stripe_order_payments`, `pulse.tenders`,
`brink.brinkOrderPayment`, `brink.brinkTenders`). Scripts:
[`sql/claude.order_payment_tender.sql`](../sql/claude.order_payment_tender.sql) (view) and
[`sql/sales_ops.order_payment_tender.sql`](../sql/sales_ops.order_payment_tender.sql)
(build, synced from the 2026-12-03 07:00 run). The view was first deployed 2026-08-05;
see version notes at the bottom.

**This view is the sanctioned wrapper around the raw payment tables. Never query those
directly** — they contain cancelled, failed, refunded, and soft-deleted payment rows that
the build already filters out (~230K rows / $43M of non-settled noise in
`pulse.order_payments` alone).

**Freshness:** the table is rebuilt once a day, so today's orders are not here until the
next morning's run. Questions about the current day go to `order_customer` for amounts.

## Why it exists

Payment tender was requested for a short-lived effort and started as a standalone view
(not columns on `order_customer`). Payment questions kept coming, so on 2026-10-05 it took
the upgrade path: a scheduled table partitioned on `business_date`, with the view kept as
the stable name users query.

## Columns

| Column | Type | Notes |
|---|---|---|
| `brink_order_id` | INTEGER | Join key to `claude.order_customer` |
| `pulse_order_id` | INTEGER | NULL for POS-only orders |
| `business_date` | DATE | Same value as on `order_customer`. Partition column: always filter it |
| `store_id` | INTEGER | Store, same as on `order_customer`. Cluster column |
| `payment_tender` | STRING | **The answer column for "how did they pay".** Lowercase. Multi-tender orders are comma-joined, largest amount first (`'cash, visa'`). See values below |
| `primary_tender` | STRING | The largest tender on the order (first element of `tenders`). NULL when `tenders` is empty (`'discount'` / `'no_payment'`). Use it for a clean one-value-per-order breakdown instead of bucketing comma strings. Cluster column |
| `tenders` | ARRAY<STRUCT<tender STRING, amount NUMERIC>> | **Per-tender amounts.** One element per distinct tender name, ordered by amount desc. Same source rule as `payment_tender`: pulse settled payments if the order has any, else brink. Empty array (never NULL) for `'discount'` / `'no_payment'`. See "Per-tender amounts" below |
| `tender_count` | INTEGER | Number of elements in `tenders` (distinct tender names, same source). `1` for a single tender, `2+` for a split, **`0` for `'discount'` / `'no_payment'`**. Never NULL. Added 2026-10-02 |
| `total_payment_amount` | FLOAT | Amount tendered, **always from Brink** (even when `tenders` came from pulse). **Duplicates `order_customer.total_payment_amount`** (verified 128,806 of 128,829 orders match over 7 days) |

Tips and change are **not** on this view as columns — read `total_tip_amount` and
`total_change` from `order_customer`.

## Per-tender amounts (`tenders`)

How much of an order each tender paid. Unnest it:

```sql
select
  t.brink_order_id
, x.tender
, x.amount
from `marketing-data-442316`.claude.order_payment_tender t
	cross join unnest(t.tenders) x
where 1=1
and t.business_date = '2026-11-18'
and t.tender_count > 1
```

Order-level sum of one tender (pattern used by the catering points audit for Givex):

```sql
, (select sum(x.amount) from unnest(t.tenders) x where x.tender like '%givex%') as givex_amount
, (select sum(x.amount) from unnest(t.tenders) x) as paid_amount
```

Worked example: order `2487069161474` = visa $292.05 + givex $10.44 = $302.49.

- **Amounts are money tendered, not sales.** They carry tax and fees, so a split cannot be
  compared to `net_sales` directly. To ask "how much food did a tender pay", subtract the
  non-food part (`paid_amount - (net_sales - total_fees_amount)`) first and decide which
  tender absorbs it.
- **Tips appear not to be in the pulse amounts** (spot checks 2026-12-03). The brink branch
  uses `brinkOrderPayment.Amount`, with `TipAmount` held separately. Don't add tips to a
  tender amount from this column.
- **The source switches per order.** A digital order with an extra in-store tender shows
  only its pulse tenders, so the array can sum to less than `total_payment_amount` (Brink).
- Two cards on the **same** tender name collapse into one element with the summed amount.

## How `payment_tender` is built

1. **Pulse names win** (they carry digital-wallet detail): `coalesce(digital_payment_medium_name, network, tenders.name)` per payment, from settled pulse payments only.
2. Else **Brink tender names**, normalized: `american express` → `amex`; any `TenderType = 'Cash'` quick-button (`exact $ amount`, `next $ amount`) → `cash`; `house account` → `house_account` (pulse spelling).
3. Else `'discount'` when `total_discount_amount > 0` and `net_sales < 1` (fully-discounted orders). **Corrected 2026-08-21** — the earlier wording here (`total_discount_amount + total_promotions_amount > 0`) named a column that does not exist on `sales_ops.order_customer`; the deployed view has it commented out, and the repo script has been synced to the deployed text.
4. Else `'no_payment'`.

Typical week (2026-07-29 → 2026-08-04): visa ~47%, doordash ~11%, mastercard ~10%,
apple pay ~7.5%, cash ~5.4%, amex ~5.3%, ubereats ~3.2%, discount ~1.9%, discover ~1.8%,
google pay, grubhub, postmates, gift card, givex, house_account, no_payment, unknown, and
a long tail of comma-joined split tenders (~0.3% of orders).

> ### 🚨 The `'discount'` branch is dead code as of 2026-08-17 — every fully-discounted order now reads `'no_payment'`
>
> Found 2026-08-21 (query-log review). The branch tests `total_discount_amount > 0`, but the
> 2026-08-17 `order_customer` build change (`sum(p.amount) * -1`, added so discounts could be summed
> with `gross_sales`) made the discount columns **negative**. A `> 0` test on a column that is now
> never positive can never fire. Measured on `sales_ops.order_customer`, stores 1111/999 excluded:
>
> | business_date | orders | `total_discount_amount > 0` | `< 0` | branch fires | would fire with the correct sign |
> |---|---|---|---|---|---|
> | 2026-08-01 | 23,765 | **0** | 1,712 | **0** | 546 |
> | 2026-08-18 | 27,690 | **0** | 2,284 | **0** | 658 |
>
> Range of `total_discount_amount` on both days: **−425.31 → 0.00**, never above zero. So ~2.4% of
> orders (658 of 27,690 on 2026-08-18) are labelled `'no_payment'` when they are fully-discounted
> orders. Note the `discount ~1.9%` figure in the distribution above was measured **2026-07-29 →
> 08-04, before the sign flip** — it was true then and is not now (Asana 1217737763361273).
>
> ### ✅ RESOLVED 2026-08-21 — deployed predicate is now
>
> ```sql
> , case when ifnull(b.total_discount_amount, 0) <> 0 and ifnull(b.net_sales, 0) < 1 then 'discount' end
> ```
>
> `<> 0` on the discount side is deliberately **sign-agnostic** — the durable choice for a column
> whose sign has already flipped once. `< 1` is the correct bound because a clean full discount lands
> on net **exactly 0** (`gross + (−gross) = 0`), and net goes *slightly negative* when a discount
> exceeds gross (2 such orders on 2026-08-01, min net −0.80). Leaving it loose is safe: the branch is
> only reached when **both** the pulse and brink tender names are NULL, so it is a fallback, not a
> primary filter, and cannot capture a genuine 50¢ paid order.
>
> **Verified through the view, not just the predicate:**
>
> | business_date | orders | `payment_tender = 'discount'` | share | `'no_payment'` |
> |---|---|---|---|---|
> | 2026-08-01 | 23,765 | 451 | **1.90%** | 343 |
> | 2026-08-18 | 27,690 | 515 | **1.86%** | 381 |
>
> That lands on the **1.9%** share this dictionary recorded for 2026-07-29 → 08-04, *before* the sign
> flip — an independent confirmation the label is back to its historical level rather than merely
> non-zero.
>
> ⚠️ **Don't "fix" the remaining gap.** The predicate matches more orders than the label does (546 vs
> 451 on 2026-08-01; 658 vs 515 on 2026-08-18). That is correct: those 95 / 143 orders were fully
> discounted **and** still carry a real tender row (gift card, partial payment), so they resolve to
> their actual tender higher up the `coalesce` and never reach the fallback. Predicate-level counts
> are an upper bound on this label by construction.
>
> **The lesson that outlived the bug: two things were wrong in one predicate, and fixing the one that
> was diagnosed re-broke the other.** The reported defect was the sign; the `< 1` bound was
> load-bearing and undiscussed, so it was rewritten to "match" the sign change and the branch stayed
> dead through a second deploy. When correcting a comparison, re-measure the *whole* predicate, not
> the clause that was named — and confirm the fix through the object users query, because a correct
> predicate can still be unreachable downstream.
>
> **The generalisable lesson, and this KB keeps meeting it from both directions:** a sign change in a
> build is not a cosmetic change. It silently rewrites the truth value of every downstream comparison
> that reads the column. `> 0` became unreachable, `< 0` became universal, and nothing errored. When a
> build changes a column's **sign, nullability, or type**, grep every reader before calling it done —
> the same rule already written up for "a build starts populating a formerly-NULL column".

**Settled-payments-in semantics:** pulse rows must be processed and not
cancelled/failed/refunded/removed/deleted; stripe detail only from `status = 'succeeded'`;
brink rows exclude `isDeleted`. **Refund transactions are excluded**, so this reflects
money in at purchase time and ignores later refunds.

## Join pattern

```sql
select
  opt.payment_tender
, count(*) as order_qty
, round(sum(oc.net_sales), 2) as net_sales
from `marketing-data-442316`.claude.order_customer oc
	left join `marketing-data-442316`.claude.order_payment_tender opt
	on opt.brink_order_id = oc.brink_order_id
where 1=1
and oc.business_date between @start and @end
and opt.business_date between @start and @end
and oc.store_id <> 1111
group by 1
order by 2 desc
```

Every `order_customer` row has exactly one row here and `payment_tender` is never NULL,
so inner vs left join gives the same result — left is the house convention.

## Gotchas

- **Broke and was redeployed 2026-09-23.** The Pulse feed reload changed `pulse.order_payments.is_processed / is_cancelled / is_failed / is_refund / is_removed` from BOOL to INT64 (0/1), and the view stopped parsing (`No matching signature for function IFNULL: INT64, BOOL`) for every query from ~07:30 to ~14:30 MT. The five predicates now compare to `1` / `0`; output and semantics are unchanged (verified: yesterday's tender mix reads visa 13,431 / doordash 3,562 / mastercard 3,054 / apple pay 2,805 / amex 1,590 / cash 1,489). Raw Pulse flag types are not stable across feed reloads — see the `order_customer` dictionary header for the full list of columns that changed.

- **Access:** since 2026-10-05 the view reads only `sales_ops.order_payment_tender`, and
  `claude` is authorized on `sales_ops`, so standard users need no grant on `pulse` /
  `brink` (the 2026-08-05 access problem is gone with the old view body).
- **The latest loaded business_date shows `'stripe'` as a placeholder tender.** Online
  card orders land in `pulse.order_payments` (tender name `Stripe`) before
  `pulse.stripe_order_payments` records the succeeded charge with its network detail, so
  the freshest day reads `stripe` instead of `visa` / `apple pay` / etc. Verified
  2026-08-05: 2,661 of 26,044 orders (10.2%) on the latest loaded date, **zero on all six
  earlier dates** — it self-heals once the stripe table catches up. For tender-mix
  reporting, exclude the latest loaded `business_date` or annotate it.
- **The view is one row per order, so you cannot find split tenders by counting rows.**
  `group by brink_order_id having count(*) > 1` returns nothing by construction (the tender
  CTEs `string_agg` down to one row per order before the join) and reads as "we have no
  split-tender orders", which is false. Use `tender_count > 1` (or, pre-2026-10-02,
  `payment_tender like '%,%'`). Measured 2026-09-02 → 10-02: the top splits are
  `cash, visa` 695 orders, `visa, cash` 365, `visa, givex` 365 ($127K, catering-shaped),
  `gift card, visa` 257. Two limits of the count: two cards on the **same** network
  collapse to one name and count once (the CTEs group by tender name, not payment line),
  and when pulse tenders exist the brink side is not consulted, so a digital order with an
  extra in-store tender counts only its pulse tenders.
- **`payment_tender` is not a clean enum.** Split tenders produce comma-joined values
  ordered by amount, so `'cash, visa'` and `'visa, cash'` are different strings. For a
  clean breakdown, either bucket any value containing a comma as `'split'` or accept the
  long tail (~0.3% of orders).
- **A tender breakdown is not a channel breakdown.** `doordash` / `ubereats` / `grubhub` /
  `postmates` here are how third-party orders *pay*. If the question is about sales
  channels, the axis is `revenue_category` on `order_customer`.
- **`total_payment_amount` is gross tendered, not sales.** It includes tips and is made
  change against; gift-card loads and tax ride along. `order_customer.net_sales` remains
  the only sales figure to quote.
- **~130 orders/month are pulse-only**: a real `payment_tender` value with a NULL
  `total_payment_amount`.
- **23 of 128,829 orders (0.018%) mismatch `oc.total_payment_amount`** (net −$190 over 7
  days). Unexplained; immaterial. Open item on the Claude Data board.
- **`unknown`** = settled payments whose tender name is unresolvable (~500/week, amounts
  near $0).
- **Filter `business_date`; it prunes now.** The table is partitioned on it (about 2.4 GB,
  30.2M rows in total as of 2026-12-03), so a date filter scans only those days.

## Version notes

**2026-10-05 (steward):** the view body moved into a daily scheduled table
`sales_ops.order_payment_tender` and the view became `select *` over it. New columns:
`store_id`, `primary_tender`, `tenders` (per-tender amounts). Same grain, same tender
rules. The repo kept the old view body until **2026-12-03**, when both scripts were synced
from the deployed text (the dictionary also still said there were no per-tender amounts,
which sent the catering points audit down a pro-rata workaround it didn't need).

**2026-10-02 (steward):** added `tender_count` — an add, so the view was redeployed with
`create or replace view` (select-list view; adds, renames and drops all need the redeploy).
Existing queries are unaffected. Live `view_definition` diffed against the repo before the
change: identical.

**2026-08-05 (same-day trim, steward):** first deploy exposed ten columns; the view was
slimmed to the five above. `payment_network` was **renamed `payment_tender`**, and
`pulse_tender_names`, `pulse_payment_amount`, `brink_tender_names`, `total_tip_amount`,
and `total_change` were **dropped** (tips and change live on `order_customer`). Any query
saved against the first deploy fails loudly with `Unrecognized name: payment_network`.
