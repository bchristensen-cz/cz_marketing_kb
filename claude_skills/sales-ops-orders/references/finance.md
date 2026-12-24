# Finance views: GL accounts and DoorDash economics

Two finance-facing marts added 2026-12-16 so nobody reads raw Brink for them (D-071, D-072).
Dictionaries: `data_dictionaries/sales_ops.rev_center_gl.md`, `data_dictionaries/sales_ops.doordash_transactions.md`.

## Sales by GL account (`claude.rev_center_gl`)

Use when someone asks for sales "by GL", "by account", "the way finance books it", or wants to tie a
category split to the P&L. Join `order_lines.rev_center_name` to `rev_center_gl.rev_center_name` on the
**exact string**.

```sql
select
  g.gl_account_code as gl_account_code
, ifnull(g.gl_account_name, concat('(no GL) ', ol.rev_center_name)) as gl_account_name
, round(sum(ol.item_gross_sales), 2) as gross_sales
, round(sum(ol.item_net_sales), 2) as net_sales
from `marketing-data-442316`.claude.order_lines ol
	left join `marketing-data-442316`.claude.rev_center_gl g
	on g.rev_center_name = ol.rev_center_name
where 1=1
and ol.business_date between @start and @end
group by gl_account_code, gl_account_name
order by gl_account_code
```

Say these with every GL answer:
- **Try 2 Combo dollars sit on the component accounts** (Soup / Salad / Sandwiches / Bowls), not 3020
  Sales - Combos, because the marts allocate the combo price to its entrées. Totals tie; the 3020 and
  component lines will not match a Brink journal one for one.
- **Gross vs net:** compare `item_gross_sales` to a GL journal (it books discounts separately), and
  report net sales from `order_customer.net_sales`, never from this split.
- Fees (`line_item_type = 'fee'`) land on 3090 Sales - Delivery Charge through `Non Food/Bev Mis`.
- Rows with no GL (Gift Cards, Discount, Promotion, Surcharge, ...) show as `(no GL) <name>`; they carry
  $0 net on current data. Keep them in the output so the total ties.
- Catering split: take `is_catering` from `order_customer` (join on `brink_order_id` + `business_date`),
  as everywhere else. 3035 Sales - Catering holds only Cater Beverages / Cater Desserts; catering food
  books to its own revenue centers (Party Trays & Food 3040, Box Lunches 3045, ...).

## DoorDash commission, fees and payout (`claude.doordash_transactions`)

Use for DoorDash commission rate, marketing / ad fees, error charges, adjustments, cancelled-but-paid
orders, net payout per order or per store, and POS-vs-portal checks. Brink (`order_customer`) stays the
sales source; this table is what DoorDash charged and paid.

**Check coverage first** (`max(transaction_date)`). The feed runs about two days behind. The 2026-05-03 onward
gap was filled 2026-12-24, so figures given before that date for May 2026 or later were incomplete.

```sql
select
  date_trunc(d.transaction_date, month) as month
, countif(d.transaction_category = 'order' and not d.is_cancelled) as completed_orders
, round(sum(d.subtotal), 2) as dd_subtotal
, round(sum(d.commission), 2) as commission
, round(safe_divide(sum(d.commission), sum(d.subtotal)), 4) as commission_rate
, round(sum(if(d.transaction_category = 'ad_fee', d.debit - d.credit, 0)) + sum(if(d.transaction_category = 'order', d.marketing_fee, 0)), 2) as marketing_and_ad_fees
, round(sum(if(d.transaction_category = 'error_charge', d.debit, 0)), 2) as error_charges
, round(sum(if(d.transaction_category = 'adjustment', d.credit - d.debit, 0)), 2) as adjustments
, round(sum(d.net_payout), 2) as net_payout
from `marketing-data-442316`.claude.doordash_transactions d
where 1=1
and d.transaction_date between @start and @end
and not d.is_ad_fee_cutover_duplicate
group by month
order by month
```

- **Per order vs Brink:** join `brink_order_id` + `business_date` to `claude.order_customer` (linked from
  ~2024-09 only). In 2026 (99.9% of orders linked) DoorDash `subtotal` was $9.62M vs $9.63M Brink `gross_sales`.
- **Third-party POS-vs-portal basis** (task 1221168672513898) can now be measured here for DoorDash instead
  of hand-coded `gross_sales` vs `gross_sales + tax` rules; UberEats and GrubHub still have no mart (their raw
  `brink` tables were last loaded in early December 2025).
- `tips` is 0; guest-paid fees (`consumer_*`) are DoorDash's revenue, not ours.
- `net_payout` sums to ~98.7% of DoorDash's payout summary; it is not a bank ledger.
