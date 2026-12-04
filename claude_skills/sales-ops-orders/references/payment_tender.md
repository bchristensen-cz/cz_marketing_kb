# Payment method / tender

> Part of the `sales-ops-orders` skill. Read `../SKILL.md` first; this file is loaded on demand. **Read it when:** the question is about how people pay (cash, card, wallets, split tenders).
> Content moved verbatim from `SKILL.md` on 2026-10-07 (progressive-disclosure restructure); the rules and dates inside are unchanged.

## Payment method / tender — `claude.order_payment_tender` (new 2026-08-05)

Payment questions ("how do people pay?", "cash vs card", "apple pay share") finally have a
home: **`claude.order_payment_tender`**, one row per `brink_order_id` on the same
population as `claude.order_customer`. The answer column is **`payment_tender`**
(lowercase; pulse digital-wallet names preferred over Brink tender names; `'discount'` and
`'no_payment'` fallbacks; split tenders comma-joined largest-first). It is a view over the
raw payment tables — **which remain off-limits directly**.

```sql
select
opt.payment_tender
, count(*) as order_qty
, round(sum(oc.net_sales), 2) as net_sales
from `marketing-data-442316`.claude.order_customer oc
	left join `marketing-data-442316`.claude.order_payment_tender opt
	on opt.brink_order_id = oc.brink_order_id
	and opt.business_date = oc.business_date
where 1=1
and oc.business_date between @start and @end
group by 1
order by 2 desc
```

Before using it, scan the gotchas in
[`data_dictionaries/claude.order_payment_tender.md`](../../../data_dictionaries/claude.order_payment_tender.md)
— the four that produce wrong answers fastest:

1. **End tender ranges at yesterday.** The table is built once a day for days through
   yesterday, so today's orders have no tender row and form a NULL group in the left join
   above. On every loaded day each order has exactly one row. The old `'stripe'` placeholder
   (10.2% of the freshest day on the pre-2026-10-05 live view) no longer appears: 0 `stripe`
   rows on 2026-11-27 to 12-03, latest loaded day included. If `stripe` ever shows as a
   tender, the stripe feed was late at build time: annotate that day.
2. **A tender breakdown is not a channel breakdown** — `doordash` here is how an order
   *paid*, not the `Third_Party` channel; that axis is `revenue_category`.
3. **`total_payment_amount` is gross tendered (includes tips), not sales** — quote
   `net_sales` from `order_customer` for sales, always.
4. **Split tenders make `payment_tender` a non-enum** — `'cash, visa'` ≠ `'visa, cash'`;
   use `primary_tender` (largest tender) for one value per order, or bucket comma values as
   `'split'` (~0.3% of orders).

**How much each tender paid** is on the view too (since 2026-10-05): `tenders` is an array of
`(tender, amount)`, largest first. `cross join unnest(t.tenders) x`, or
`(select sum(x.amount) from unnest(t.tenders) x where x.tender like '%givex%')` for one
tender's share of an order. Amounts are money tendered (tax and fees included), not sales.
Never say per-tender amounts are unavailable.

The view is now a wrapper over the daily table `sales_ops.order_payment_tender` (built
14:00 UTC = 07:00 MST / 08:00 MDT), so the current day isn't in it until tomorrow morning.
