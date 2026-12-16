# Recipes — validated query templates

> Part of the `sales-ops-orders` skill. Read `../SKILL.md` first; this file is loaded on demand. **Read it when:** you are about to write SQL for sales, menu mix, combos, modifiers, VTO/limited-time items, store or channel breakdowns.
> Content moved verbatim from `SKILL.md` on 2026-10-07 (progressive-disclosure restructure); the rules and dates inside are unchanged.

## Recipes

**Intraday pacing — "how is today running versus comparable days at this hour?" (steward pattern, mined 2026-09-07):**

Compare cumulative order counts at fixed wall-clock cutoffs, not day totals — a partial day against full days is the classic false alarm. Use `order_datetime_local` (DATETIME, store-local), never `order_timestamp_utc`. Pick the comparison set explicitly and label it: the same weekday for the prior four weeks, plus the holiday-aligned LY day if today is a holiday (Labor Day 2026-09-07 ↔ 2025-09-01) and a plain LY weekday as the non-holiday baseline. Always carry `max(order_datetime_local)` so the reader sees where today's data stops — intraday reloads land hourly at :02, so "today" is stale by up to an hour. Restrict `revenue_category` / `is_catering` to the population being paced; catering orders carry their *service*-date timestamp and distort a same-hour read. Hour-of-day against **2024** is not comparable (12-hour clock defect, see top of file).
```sql
select
oc.business_date
, format_date('%a', oc.business_date) as dow
, count(*) as orders_day
, countif(time(oc.order_datetime_local) < time '11:00:00') as thru_11
, countif(time(oc.order_datetime_local) < time '12:00:00') as thru_12
, countif(time(oc.order_datetime_local) < time '13:00:00') as thru_13
, countif(time(oc.order_datetime_local) < time '14:00:00') as thru_14
, max(oc.order_datetime_local) as last_order
from `marketing-data-442316`.claude.order_customer oc
where 1=1
and oc.business_date in ('2025-09-01', '2025-08-25', '2026-08-10', '2026-08-17', '2026-08-24', '2026-08-31', '2026-09-07')
and oc.is_catering = false
and oc.revenue_category = 'Digital'
group by 1, 2
order by 1
```

**Daily net sales by channel (last 30 days):**
```sql
select
oc.business_date
, oc.revenue_category
, round(sum(oc.net_sales), 2) as net_sales
, count(*) as orders
from `marketing-data-442316`.sales_ops.order_customer oc
where 1=1
and oc.business_date >= date_sub(current_date('America/Denver'), interval 30 day)
and oc.store_id not in (1111, 999)
group by 1, 2
order by 1, 2
```

**Sub-channel split — in-store / digital pickup / CZ Delivery / third party (added 2026-09-18):** `revenue_category` is the rollup and does not split Digital into pickup vs delivery, which is why analysts keep rebuilding a channel CASE from `destination` (five different shapes observed 09-16/17). Compose it from the two canonical pieces instead — the rollup for everything, `destination = 'CZ Delivery'` (§6) for the one split the rollup lacks. Never test `destination in ('DoorDash', …)` or `order_source = 'Checkmate'` for third party: `revenue_category = 'Third_Party'` already is that list, and the two-value pickup lists seen in the wild (`'Online Takeout', 'Good Life Lane'`) drop every other digital destination into "In store".
```sql
select
case
	when oc.revenue_category = 'Third_Party' then 'Third party'
	when oc.destination = 'CZ Delivery' then 'CZ Delivery'
	when oc.revenue_category = 'Digital' then 'Digital pickup'
	when oc.revenue_category = 'In-Store' then 'In store'
	else oc.revenue_category
	end as channel
, count(*) as orders
, round(sum(oc.net_sales), 2) as net_sales
, round(avg(oc.net_sales), 2) as avg_check
from `marketing-data-442316`.claude.order_customer oc
where 1=1
and oc.business_date >= date_sub(current_date('America/Denver'), interval 30 day)
and oc.is_catering = false
group by 1
order by 2 desc
```
Catering and Fundraiser fall through the `else` with their own names; state whether they are in scope (protocol item 3).

**Annual spend tiers — "who are our $1,000+/year customers?" (added 2026-09-18):** do not re-aggregate `order_customer` for this. `customer_attribute.net_sales_l365` / `orders_l365` are the trailing-365-day spend and order count per person customer, rebuilt daily, store 1111 excluded, and since 2026-09-18 they come with a catering subset (`catering_orders_l365`, `catering_net_sales_l365`) so the standard catering exclusion is a subtraction, not a rescan. All four are exposed on `claude.order_customer`, so a standard user gets them by taking one row per `mapped_cust_id` (the columns repeat on every order of the customer — dedupe, never sum them across orders). Two things to state: the window is **365 days to `attribute_asof_date`** (yesterday, not `max(business_date)`, whose last day is the partial intraday partition), and **catering is 23.3% of chain-wide `net_sales_l365`** ($20.10M of $86.38M on the 2026-09-18 build) even though only 277 customers mix catering and individual orders — include it and every top band fills with catering accounts, so the exclusion is a real fork, not a footnote.
```sql
with cust as (
select
ca.mapped_cust_id
, ca.net_sales_l365 - ca.catering_net_sales_l365 as spend
, ca.orders_l365 - ca.catering_orders_l365 as orders
from `marketing-data-442316`.sales_ops.customer_attribute ca
where 1=1
and ca.orders_l365 - ca.catering_orders_l365 > 0
)
select
case
	when c.spend >= 5000 then 'e. $5,000+'
	when c.spend >= 3000 then 'd. $3,000-4,999'
	when c.spend >= 2000 then 'c. $2,000-2,999'
	when c.spend >= 1000 then 'b. $1,000-1,999'
	else 'a. under $1,000'
	end as tier
, count(*) as customers
, round(sum(c.spend)) as net_sales_l365_ex_catering
, round(avg(c.spend), 2) as avg_spend
, round(avg(c.orders), 1) as avg_orders
from cust c
group by 1
order by 1
```
Standard-user form: replace the `cust` CTE with `select distinct oc.mapped_cust_id, oc.net_sales_l365 - oc.catering_net_sales_l365 as spend, oc.orders_l365 - oc.catering_orders_l365 as orders from claude.order_customer oc where oc.business_date >= date_sub(current_date('America/Denver'), interval 365 day) and oc.customer_type = 'person' and oc.orders_l365 - oc.catering_orders_l365 > 0`.

To describe *how* a tier orders (channel mix, check size, share of orders over $60), take the tier's `mapped_cust_id`s from the dimension and join them to the last 365 days of `claude.order_customer` — the fact scan is then filtered to the tier, and the channel split is the recipe above.

**Identified customer counts (person only):** *(rewritten 2026-09-08 — `mapped_cust_id` and `customer_type` now live on `order_sequence`; on `claude.order_customer` they are still exposed directly and the join is unnecessary)*
```sql
select
date_trunc(oc.business_date, month) as month
, count(distinct os.mapped_cust_id) as customers
, count(*) as orders
, round(sum(oc.net_sales), 2) as net_sales
from `marketing-data-442316`.sales_ops.order_customer oc
	join `marketing-data-442316`.sales_ops.order_sequence os
	on os.brink_order_id = oc.brink_order_id
	and os.business_date = oc.business_date
where 1=1
and oc.business_date >= date_sub(current_date('America/Denver'), interval 365 day)
and os.business_date >= date_sub(current_date('America/Denver'), interval 365 day)
and oc.store_id not in (1111, 999)
and os.customer_type = 'person'
group by 1
order by 1
```

**First-time vs repeat orders (last 30 days):**

`order_sequence` is not pre-filtered, so the `customer_type` test belongs in the CASE — without it every aggregator and kiosk order lands in "Repeat" and swamps the split.
```sql
select
oc.business_date
, case
    when os.brink_order_id is null then 'Unidentified'
    when os.customer_type <> 'person' then 'Non-person'
    when os.customer_order_count = 1 then 'First-time'
    else 'Repeat'
  end as guest_type
, count(*) as orders
, round(sum(oc.net_sales), 2) as net_sales
from `marketing-data-442316`.sales_ops.order_customer oc
	left join `marketing-data-442316`.sales_ops.order_sequence os
	on os.brink_order_id = oc.brink_order_id
	and os.business_date = oc.business_date
where 1=1
and oc.business_date >= date_sub(current_date('America/Denver'), interval 30 day)
and os.business_date >= date_sub(current_date('America/Denver'), interval 30 day)
and oc.store_id not in (1111, 999)
group by 1, 2
order by 1, 2
```

**Top items by quantity (entrées, last 90 days):**
```sql
select
ol.item_name
, ol.item_size
, sum(ol.qty) as qty
, round(sum(ol.item_gross_sales), 0) as gross_sales
from `marketing-data-442316`.sales_ops.order_lines ol
where 1=1
and ol.business_date >= date_sub(current_date('America/Denver'), interval 90 day)
and ol.store_id not in (1111, 999)
and ol.line_item_type = 'item'
and ol.item_type = 'Entree'
group by 1, 2
order by 3 desc
limit 25
```

**Entrée units split standalone vs inside a Try 2 Combo (verified 2026-07-28):**

> **Changed 2026-11-25:** digital Try 2 entrées are now priced `item` lines (the header's price is split across them by item price, header set to $0). They have `composite_item_id` NULL and `parent_rev_center_name = 'Try 2 Combo'`, so the standalone test must also exclude that parent, as below. The zero-priced slot now holds only Mixed Soup flavor picks (POS since 2026-11-04, digital since 2026-12-01).

> **"In a Try 2" is `parent_rev_center_name = 'Try 2 Combo'`, never `parent_item_grp_name like 'Try 2 Combo%'`.** They agree on almost every line, but `parent_item_grp_name` is NULL on combos with no composition, so the `like` misses them (week of 2026-11-30: 548,164 lines on both, 5 more on `parent_rev_center_name` only). Measured 2026-12-08.

An entrée appears in `order_lines` in **three** distinct shapes. Getting these wrong is the single easiest way to produce a confidently wrong item number — see the taxonomy note below.

```sql
select
date_trunc(ol.business_date, week(monday)) as week
, case
    when ol.line_item_type = 'item' and ol.composite_item_id is not null then 'Combo component (POS, priced)'
    when ifnull(ol.parent_rev_center_name, '') = 'Try 2 Combo' and ol.line_item_type = 'item' then 'Combo component (digital, priced)'
    when ol.line_item_type = 'modifier' then 'Combo slot (zero-priced)'
    when ol.line_item_type = 'item' then 'Standalone'
  end as sale_shape
, sum(ol.qty) as units
, round(sum(ol.item_gross_sales), 2) as gross_sales
from `marketing-data-442316`.sales_ops.order_lines ol
where 1=1
and ol.business_date between @start and @end
and ol.store_id not in (1111, 999)
and ol.item_name = 'Ultimate Grilled Cheese'
and ol.is_catering = false
group by 1, 2
order by 1, 2
```

**Sales units and production units for an item (D-068, D-069, verified 2026-12-09):**

The standard item-units query. Sales units count only lines where the item was sold (standalone or priced Try 2 component); production units add every `$0` line where the item went out inside something else. Keep `line_shape` in the output so a planner can weight it.

```sql
select
ol.item_id
, ol.item_name
, ol.item_size
, case
	when oc.revenue_category = 'Catering' then 'catering'
	when oc.revenue_category = 'Fundraiser' and oc.order_source is null then 'in-store'
	when oc.revenue_category = 'Fundraiser' then 'takeout'
	when oc.destination = 'To Stay' then 'in-store'
	else 'takeout'
  end as channel
, case
	when ol.line_item_type = 'item' and (ol.composite_item_id is not null or ifnull(ol.parent_rev_center_name, '') = 'Try 2 Combo') then 'sold: Try 2 component'
	when ol.line_item_type = 'item' then 'sold: standalone'
	else concat('inside: ', ifnull(ol.parent_item_grp_name, ol.parent_rev_center_name))
  end as line_shape
, sum(case when ol.line_item_type = 'item' then ol.qty else 0 end) as sales_units
, sum(ol.qty) as production_units
from `marketing-data-442316`.claude.order_lines ol
	join `marketing-data-442316`.claude.order_customer oc
	on oc.brink_order_id = ol.brink_order_id
	and oc.business_date = ol.business_date
where 1=1
and ol.business_date between @start and @end
and oc.business_date between @start and @end
and ol.store_id not in (1111, 999)
and ol.item_id in (@item_ids)
group by 1, 2, 3, 4, 5
order by 1, 3, 4, 7 desc
```

Half Tomato Basil Soup (642360748), 2026-11-30 to 12-05: **16,063 sales units** (in-store 6,942, takeout 9,121, catering 0) vs **18,038 production units** (+12.3%): 1,565 in catering boxes, packages and trays, 405 across Try 2 slots, Mixed Soup flavors and other soups' modifiers, 5 trays on takeout orders.

- **Filter by `item_id`, not name.** Each size is its own id; Kids Tomato Basil is 642361964.
- **Production units are unweighted.** A Mixed Soup flavor line is half a portion and a 15-count tray line may stand for many servings, but each counts as its `qty`. Apply portion weights per `line_shape` outside this query until a weight table exists.
- Do not drop the production column to make a sales number; drop shapes instead (`sales_units` already does).
- **Per-store-day demand rate (steward's launch-forecast convention, query log 2026-12-15).** For "how many will a store sell per day" the steward counts every line of the item's ids **except** `$0` `modifier` lines typed `Other` that are not `item_size = 'Kids'` (Mixed Soup flavors, Try 2 slots) and lines whose `parent_rev_center_name = 'Party Trays & Food'`. Kids `Other` modifiers stay in: they are the kid's soup inside a Kids Meal, and the 10-09..11-02 check found no order holding a Kids item both ways. The denominator is every trading store-day from `order_customer` (stores that sold none count as 0), not only the days the item sold. Label it a demand rate, never sales or production units.

### Combo line taxonomy — the three shapes (steward finding 2026-07-28)

> **Since 2026-11-25** the third shape is gone for digital Try 2: those entrées are `item` lines carrying their share of the combo price, `composite_item_id` NULL, parent `Try 2 Combo`. History was restated at the next 5am reload. The table below describes the build before that date.

| Shape | Filter | Carries revenue? |
|---|---|---|
| **Standalone** | `line_item_type = 'item'` and `composite_item_id is null` | Yes — full menu price |
| **Combo component (priced)** | `line_item_type = 'item'` and `composite_item_id is not null`, `parent_rev_center_name = 'Try 2 Combo'` | **Yes** — real allocated price (~$6.64/line for UGC) |
| **Combo slot (zero-priced)** | `line_item_type = 'modifier'` **and `parent_rev_center_name = 'Try 2 Combo'`** | No — ~$0.01/line; the entrée recorded as a modifier selection |

#### Item questions default to UNITS — dollars are opt-in and warned (steward rule 2026-07-30)

The three sale shapes carry **three different prices for the same sandwich**, so a per-item
dollar total is not the figure it looks like. Ultimate Grilled Cheese, 2026-05-03 →
2026-06-27, non-catering, store 1111 excluded:

| Sale shape | Units | Gross | **Per unit** |
|---|---|---|---|
| Sold alone | 24,125 | $215,890 | **$8.95** ← menu price |
| In a combo, paid | 47,461 | $315,280 | **$6.64** ← allocated, 26% under menu |
| In a combo, free | 37,623 | $386 | **$0.01** |
| **Blended** | **109,209** | **$531,556** | **$4.87** |

**A blended average price lands 46% below the menu price** — and it moves with combo mix,
not with any pricing decision. Two items on the same menu price will show different average
prices purely because one gets bundled more often. This is the most quotable wrong number
the mart can produce.

- **Report units unless dollars were explicitly asked for.**
- **When you do report dollars**, say in the same sentence that combo components are booked
  at an allocated price and that this is *gross* — it will not tie to net sales.
- **A revenue number someone needs to reconcile is not an item question.** Use order-level
  `net_sales` from `order_customer` and say why you switched.

`artifacts/item-sales-builder.html` enforces this same default, so chat answers and the
report builder agree.

#### 🚨 "Did this order contain a salad?" is NOT `line_item_type = 'item'` (observed 2026-08-27)

The taxonomy above is usually read as a *revenue* rule. It is also a **presence** rule, and
that is where campaign-lift analysis quietly breaks. Observed in a live Braze experiment
query on 2026-08-27:

```sql
-- WRONG for a "bought a salad" test
select distinct brink_order_id
from `marketing-data-442316`.sales_ops.order_lines
where business_date between '2026-08-24' and '2026-08-26'
  and line_item_type = 'item'
  and rev_center_name = 'Salads'
```

`line_item_type = 'item'` keeps standalone sales **and** priced combo components, but drops
the **zero-priced combo slot** — the entrée recorded as a `modifier` selection. That third
shape is not a rounding error: for the entrée classes it applies to, the split between priced
components and $0 modifier lines runs roughly **56/44 across all 88 stores and both combo
types** (documented in the taxonomy above). The *why* is settled: it is the POS-vs-digital channel split described in the taxonomy note corrected 2026-07-30, and since 2026-09-24 it is also visible on the dimension side as separate `item_id`s per channel (Try 2: POS 642388932 / 642388929 / 642388930 `$0` composites vs Pulse 642361973 `$12.99`; Kids Combo: POS 643647054 vs Pulse 642361971, see the `order_lines` dictionary Kids Meals gotcha). So a Try 2 Combo
containing a salad can register as "did not buy a salad", and it does so **only for combo
buyers** — a behavioural segment, not a random sample. In a lift test that is a biased
denominator, not noise. **Since 2026-11-25 this no longer holds for Try 2**: digital entrées are
priced `item` lines, so `line_item_type = 'item'` catches both channels. Kids Combo still splits.

**For "did the order contain X", ask about presence and ignore `line_item_type`:**

```sql
select distinct ol.brink_order_id
from `marketing-data-442316`.claude.order_lines ol
where 1=1
and ol.business_date between @start and @end
and ifnull(ol.item_type, '') not in ('Discount', 'Promotion')
and ifnull(ol.rev_center_name, '') not in ('Discount', 'Promotion')
and ifnull(ol.line_item_type, '') not in ('discount', 'promotion')
and 'Salads' in (ifnull(ol.rev_center_name, ''), ifnull(ol.parent_rev_center_name, ''))
```

Testing `rev_center_name` **or** `parent_rev_center_name` catches all three shapes, because
the combo slot carries its category on the parent. Keep the discount/promotion exclusion —
promotion lines pass the standalone-sale test and named promotions collide with item names.

**Generalisable rule: a revenue filter and a presence filter are different questions.** Same
family as the filter-vs-breakout rule in `ask-a-data-question` — reusing one for the other is
how a control group ends up measured differently from a treated one.

**Entrée categories per order (steward query pattern, mined 2026-11-24; not a ratified metric).**
"How many orders mix a soup and a salad" is the same presence question counted per order. The
steward's final form counts distinct entrée categories over item lines **plus** the zero-priced
combo slot (`modifier` with `parent_rev_center_name = 'Try 2 Combo'`). Counting `item` lines
only, his first pass, drops the digital Try 2 entrées and so undercounts multi-category orders
on digital only (true before 2026-11-25; since then digital Try 2 entrées are `item` lines and
the extra slot term only adds the Mixed Soup flavor picks, on both channels since 2026-12-01). Counting every modifier line overcounts, because ordinary customizations are
modifiers too.

```sql
count(distinct if(ol.line_item_type = 'item'
    or (ol.line_item_type = 'modifier' and ol.parent_rev_center_name = 'Try 2 Combo')
  , ol.rev_center_name, null)) as entree_categories
-- with ol.rev_center_name in ('Soups', 'Bowls', 'Sandwiches', 'Salads')
-- grouped by brink_order_id, business_date; left join from order_customer so 0-entrée orders stay in the denominator
```

State the denominator (all orders vs orders with at least one entrée) and the catering scope.

#### Order mix by meal — count meals, not components (ledger D-070, steward rule 2026-12-09)

When orders are split into menu categories shown side by side ("share of orders with a Try 2 /
a soup / a salad…"), **each line may land in one row only.** Anything inside a Try 2 counts
toward Try 2 and nowhere else; a soup, salad or sandwich counts only when it was bought on its
own. The presence filter above is the right tool for a single yes/no question ("did the order
contain a salad at all?"); it is the wrong tool for a mix, because a soup inside a Try 2 then
lands in both the Soups row and the Try 2 row.

Observed 2026-12-09 in the guest-checkout readout: a presence-style Soups row read **62.6%
guest vs 57.6% signed in** and ranked above Try 2 (55%). Counted as meals it is **23.9% vs
20.3%** soup on its own, and bowls (33%) had been left off entirely. Two audits passed the
first version because both re-derived the same overlapping definition: they checked the
arithmetic, not whether the rows were separate purchases.

```sql
-- per order; left join from order_customer so orders with no matching line stay in the denominator
, max(if(ol.parent_rev_center_name = 'Try 2 Combo', 1, 0)) as try2
, max(if(ol.line_item_type = 'item' and ol.parent_rev_center_name = ol.rev_center_name and ol.rev_center_name = 'Bowls', 1, 0)) as bowl
, max(if(ol.line_item_type = 'item' and ol.parent_rev_center_name = ol.rev_center_name and ol.rev_center_name = 'Soups', 1, 0)) as soup_alone
, max(if(ol.line_item_type = 'item' and ol.parent_rev_center_name = ol.rev_center_name and ol.rev_center_name = 'Sandwiches', 1, 0)) as sandwich_alone
, max(if(ol.line_item_type = 'item' and ol.parent_rev_center_name = ol.rev_center_name and ol.rev_center_name = 'Salads', 1, 0)) as salad_alone
, max(if(ol.line_item_type = 'item' and ol.parent_rev_center_name = ol.rev_center_name and ol.rev_center_name = 'Kids Meals', 1, 0)) as kids_meal
-- add-ons the same way: 'Foutain Beverages' (sic), 'Desserts', 'Bottled Beverages', 'Sides/Misc Items'
-- keep the discount/promotion exclusions on item_type and rev_center_name
```

- **Meals:** Try 2, bowl, kids meal, soup / salad / sandwich on its own. **Add-ons:** fountain
  drink, dessert, bottled drink, side. Label the standalone rows "on its own" so nobody reads
  them as total soup demand.
- **What goes into a Try 2** (soup vs salad vs sandwich slots) is a separate breakdown with its
  own denominator (Try 2 orders), labelled as such, never rows beside Try 2.
- **Rows may still co-occur** on one order (a Try 2 plus a soup on its own is two purchases), so
  the rows need not sum to 100%. What is forbidden is one *line* feeding two rows.
- **Check before shipping any category chart:** every line maps to at most one row. If a line
  can satisfy two row filters, the rows overlap and the chart double counts.

#### Equivalent formulation without `line_item_type` (verified 2026-07-30)

`line_item_type` is a POS-internal concept — **"item" vs "modifier" means nothing to a
business user**, and exposing it in a user-facing tool invites the wrong question. The same
four shapes are fully separable from `composite_item_id` and `parent_rev_center_name`
alone, which name things people recognise:

| Shape | Filter | Plain English |
|---|---|---|
| Sold alone | `composite_item_id is null and parent_rev_center_name = rev_center_name` | Bought on its own |
| In a combo, paid | `composite_item_id is not null` | The priced half of a Try 2 Combo |
| In a combo, free | `composite_item_id is null and parent_rev_center_name = 'Try 2 Combo'` | The zero-priced slot |
| In a catering box | `composite_item_id is null and ifnull(parent_rev_center_name, '') not in ('Try 2 Combo','Discount','Promotion') and ifnull(parent_rev_center_name, '') <> ifnull(rev_center_name, '')` | Box Lunches / Party Trays |

The tell for a standalone line is that its **`parent_rev_center_name` equals its own
`rev_center_name`** — an unbundled item is its own parent. Verified to produce identical
numbers to the `line_item_type` version on the four-item test set over 2026-05-03 →
2026-06-27: 211,033 sold alone / 90,226 in-combo paid / 71,330 in-combo free / 19,638
catering box, and $1,260,795 Utah gross either way. Use whichever is clearer for the
audience; **prefer this one in anything a non-analyst will read.**

- **`line_item_type = 'item'` is NOT the same as "standalone."** For Ultimate Grilled Cheese over 2026-05-03 → 2026-06-27: 71,586 `item` lines, but only **24,125** were standalone — the other **47,461** were priced combo components. Treating all `item` lines as standalone overstates standalone units ~3x and understates combo units.
- **The two combo shapes are mutually exclusive per `combo_order_line_item_id`** (verified: 47,461 groups have exactly one priced component line and zero modifier lines; 37,623 have exactly one modifier line and zero component lines). So **combo units = component lines + modifier lines, with no double-counting.** **Corrected 2026-07-30: the two shapes are a CHANNEL split, not a per-slot quirk.** Sandwich lines, 2026-06-30 → 2026-07-29, store 1111 excluded: in-store POS produced 209,982 priced components and only **29** zero-priced slots; digital produced 143,097 zero-priced slots and only **172** priced components. It is ~99.9% clean in both directions. So `composite_item_id is not null` is very nearly a proxy for `pulse_order_id is null`, and any analysis that filters to one combo shape has silently filtered to one channel. The earlier "appears across all 88 stores, so it isn't a split" reasoning was wrong — both channels operate in all 88 stores, which is exactly why the store test couldn't see it. **Test the candidate dimension, not a dimension that happens to be uniform.**
- **Revenue lives in the first two shapes, not just the first.** The priced combo components carried $315,280 of gross for UGC in that window vs $215,890 standalone — so "essentially all revenue is in standalone lines" is false. For revenue-per-unit, divide by standalone + component lines; exclude the zero-priced modifier lines.
- Box Lunches (catering) also surface entrées as zero-priced `modifier` lines with `parent_rev_center_name = 'Box Lunches'` — another reason to settle the catering question up front.
- 🚨 **The same channel split applies to paid ADD-ONS, and there it costs you a whole `item_id`** (observed 2026-09-16). A protein or topping add-on is recorded as `line_item_type = 'modifier'` with `item_modifier = 'Add'` on digital orders, and as `line_item_type = 'item'` on in-store POS — **under two different `item_id`s**. Cottage cheese is 643644590 (digital modifier) and 643644591 (POS item); ham is 643538356 / 642369565. So an attach rate written as `item_id = 643644590 and item_modifier = 'Add'` silently measures digital only, and the POS half never appears as a zero — it appears as a smaller, entirely plausible number. Resolve add-ons the way §5 resolves sizes: **discover by name across `item_id`, `line_item_type`, `item_modifier` and `rev_center_name` first**, then filter on the resolved id set — `(item_id = 643644590 and item_modifier = 'Add') or (item_id = 643644591 and line_item_type = 'item')`. `'Extra'` and `'No'` are separate `item_modifier` values on the digital id and are **not** add-on purchases (`'No'` is a removal); count only `'Add'`. Related: `rev_center_name = 'Modifiers'` with `line_item_type = 'item'` is the POS add-on population as a whole.
- ✅ **Fixed 2026-11-04 — orphaned modifiers now roll up to their combo header** (`parent_*`, `combo_order_line_item_id`, `item_type = 'Other'`), so the warning below applies only to saved results computed before that restate. Original note: ⚠️ **The "in a catering box" test catches orphaned modifiers** (found 2026-07-31). Modifiers attached to *priced combo components* (mostly POS Kids Combo selections — `Kids Tomato Basil Soup`, `Sprite`, …) get `parent_rev_center_name` = their **own description** because the mart's parent join misses combo components — 50,734 lines / 171 stray values over 2026-05-01 → 2026-07-30. Those lines satisfy `composite_item_id is null and parent <> rev_center and parent not in (...)` and would be misfiled as catering-box. Before running a shape breakdown, restrict to lines whose `parent_rev_center_name` is in the known rev-center list (see the `order_lines` dictionary gotcha), or add `and ifnull(ol.rev_center_name, '') <> 'Modifiers'` when the item can appear as a kids-combo/drink selection.

### Modifier / customization analysis — digital orders ONLY (verified 2026-07-30)

**`order_lines` carries essentially no modifier detail for in-store POS orders.** Standalone sandwiches
2026-06-30 → 2026-07-29, store 1111 excluded: **25** explicit ingredient changes across **65,276** POS lines
(0.0%) against **23,453** across **63,027** digital lines (37.2%). Priced combo components — which are the POS
combo shape — have **zero** attached modifiers across all 210,154 lines. This is a capture gap, not behavior:
a guest at the counter can obviously say "no tomato."

**Consequences, all mandatory:**

1. **Never report a company-wide modification rate.** Any rate is a *digital* rate. Filter
   `ol.pulse_order_id is not null` explicitly and say so — leaving POS in the denominator halves the number
   with no warning. Whether Brink records in-store modifiers at all is an open upstream question
   (Asana `KB finding: no in-store modifier capture`).
2. **`item_modifier = 'With'` is a build selection, not a modification.** The seven values are `With`, `No`,
   `Add`, `Substitute`, `Extra`, `None`, `For`. **A customization is `No` / `Add` / `Substitute` / `Extra`.**
   `With` covers the bread choice (`Ciabatta` 53,052, `Ancient Grain` 10,121) and the combo entrée slot, and it
   fires on **99.9%** of digital sandwiches because it's a required step. Counting any modifier line as
   "modified" returns ~99.9% — a technically-correct, completely useless number.
   **Bread mix questions:** one bread line is one sandwich only on Try 2 Combos, standalone sandwiches,
   standard box lunches and kids grilled cheese. A party tray carries ONE bread line for 12-24 sandwiches
   (report trays), Variety box lunches carry none, and only digital orders record bread. Ids, measured mix
   and caveats: `order_lines` dictionary gotcha "Bread choice" (2026-12-01).
3. **Also require `rev_center_name = 'Modifiers'` on the change.** A `No` line can point at a dessert or a
   side (`No Chocolate Dipped Strawberry`, 2,896 lines) — that's a combo-slot decline, not an ingredient edit.

**Join key:** modifier lines attach to the parent item line on **(`brink_order_id`, `order_item_id`)** — the
modifier's `order_item_id` holds the *parent's* order-item id, and its own identity is `item_id_seq_num`.
Do **not** join on `combo_order_line_item_id`; it groups the whole combo.

> **⚠️ Inside a Try 2 Combo, modifiers cannot be attributed to a specific entrée.** All modifiers for every
> slot hang flat off the *combo parent's* `order_item_id`, siblings of the entrée slot lines themselves. Over
> 2026-06-30 → 2026-07-29, non-catering, **143,123 of 143,124** sandwich-bearing combos also held a
> soup/salad/bowl — so "No Roma Tomato" belongs to either entrée with no way to tell. The tell is in the data:
> the top changes on sandwich-bearing combos include `Add Salad Tortilla Strips` (8,157), `Add Radiatore Noodle`
> (7,802) and `Add Wild Rice Blend` (4,174), which are soup and salad ingredients.
>
> **So report the standalone rate as the answer and the combo rate as an upper bound**, never a blended number
> without both stated. Sandwiches, last 30 days, digital, non-catering: **37.2% standalone (exact, 1.61 changes
> each) vs 49.3% in-combo (ceiling, 2.04 each)**; blended 45.6% of 206,122.

**Try 2 Combo count and composition:**
```sql
select
ol.parent_item_grp_name
, count(distinct ol.combo_order_line_item_id) as combos
from `marketing-data-442316`.sales_ops.order_lines ol
where 1=1
and ol.business_date >= date_sub(current_date('America/Denver'), interval 30 day)
and ol.store_id not in (1111, 999)
and ol.parent_rev_center_name = 'Try 2 Combo'
group by 1
order by 2 desc
```

### Identify VTO / limited-time items by first appearance (steward pattern, mined 2026-08-22)

There is no `is_limited_time` / `is_vto` flag on any item table, so a "which items are seasonal
rotations vs core menu?" question has to be answered from **when an item first appears in
`order_lines`**. The steward iterated this shape ~10 times on 2026-08-22 while building a
`sales_ops.vto_items` dimension.

> **✅ `sales_ops.vto_items` is now deployed — this section's earlier "not deployed, use the pattern
> inline" warning is retracted (verified against `INFORMATION_SCHEMA.TABLES`, 2026-08-25).** Prefer
> the table for current launches; the pattern below is a different, older definition, kept for
> re-deriving membership on another cutoff.
>
> **The deployed table is not the pattern's output** (rewritten 2026-10-29, checked 2026-12-04).
> It is a plain (unpartitioned, unclustered) 6-column dimension rebuilt every Monday 13:00 UTC
> from `sales_ops.item_daily` + `sales_ops.items`:
>
> | Column | Type |
> |---|---|
> | `launch_date` | DATE |
> | `item_id` | INT64 |
> | `item_name` | STRING |
> | `item_size` | STRING |
> | `item_grp_name` | STRING |
> | `rev_center_name` | STRING |
>
> Membership as deployed: `item_id`s whose first day above 25 total lines (counting only days with
> `lines_as_item > 0`, history from 2024-11-01) falls in the last 91 days and that have had a day
> above 100 total lines (`launch_date` = the first such day).
> It is **not** limited to entrees or non-catering (live rows include fountain beverages and
> catering box lunches) and it holds only current launches (11 rows on 2026-11-30), so a
> trailing-52-week VTO join now sees current launches only. `sql/sales_ops.vto_items.sql` in the
> repo is a different, undeployed revision (steward call pending). The pattern's
> `max_date` and `is_current_vto` **are not in the table** — a "is this VTO currently running?" test
> has to be derived at query time (`launch_date > current_date('America/Denver') - 91`, or a
> `max(business_date)` back on `order_lines`), not selected. Join on `item_id`; it is the grain.
> **The missing end date is now a measured cost (2026-09-09):** two analysts re-derived launch
> *and* end windows from `order_lines` on the same day (≥60%-of-active-stores "chainwide" test,
> 2 × 20 GiB over 2019→today; 180-day `min(business_date)` list) because the scorecard needs both
> edges of the campaign window and neither knew this table existed. Adding `end_date` here retires
> that scan (Asana 1218319740414409).
>
> Observed in use 2026-08-24 (analyst weekly scorecard): `join sales_ops.vto_items v on v.item_id =
> ol.item_id` to sum `item_gross_sales` for trailing-52-week and past-week VTO revenue. That is the
> intended use. See the join-pruning caution in the tenth-business-day notes below — the same query
> joined `order_lines` to `order_customer` on `brink_order_id` alone, with no `business_date`
> equality, and billed 10.71 GiB.

```sql
with items as (
	select
	ol.business_date
	, ol.item_id
	, ol.item_name
	, count(distinct ol.brink_order_id) as order_cnt
	from `marketing-data-442316`.claude.order_lines ol
	where 1=1
	and ol.business_date >= '2024-11-01'
	and ol.is_catering = false
	and ol.item_type = 'Entree'
	group by 1,2,3
	having count(distinct ol.brink_order_id) > 25
)
, vto_items as (
	select
	i.item_id
	, i.item_name
	, min(i.business_date) as min_date
	, max(i.business_date) as max_date
	, case when min(i.business_date) > current_date('America/Denver') - 91 then 1 else 0 end as is_current_vto
	from items i
	group by 1,2
	having min(i.business_date) > '2025-01-15'
)
select * from vto_items order by min_date desc
```

Four things in it are deliberate and worth reusing:

1. **First appearance is the discriminator.** `having min(business_date) > <cutoff>` where the
   cutoff sits comfortably after the history floor: an item whose first-ever line is *after* the
   window opened is a new or rotating item, whereas a core-menu item appears on day one. The
   cutoff must be later than the scan start (`2024-11-01` scan, `2025-01-15` cutoff) or every item
   qualifies.
2. **Group by `business_date` first, then roll up.** The inner CTE keeps the partition column in the
   `group by` so pruning still applies, and the outer CTE collapses to `min`/`max`. It looks
   redundant and isn't — flattening it into one `group by item_id` costs the same read but loses
   the per-day counts that make step 3 work.
3. **`having count(distinct brink_order_id) > 25` is a per-day noise floor**, not a popularity
   filter. It removes test SKUs, one-off POS mistakes and single-store experiments that would
   otherwise each present as a "new item" with a first-appearance date.
4. **Key on `item_id`, carry `item_name`.** Names get re-used and re-cased across rotations; the id
   is what makes "first seen" meaningful.

Scope notes: `item_type = 'Entree'` reflects that VTOs are entrees — widen it deliberately, and
remember `item_type` is the closed 8-value domain (menu categories live in `rev_center_name`).
`is_catering = false` keeps catering-only SKUs out. And `select *` on `order_lines` for this is
expensive — the steward's own `select *` variant billed **27.12 GiB** against **3.43 GiB** for the
column-projected equivalent over the same window.

### Order platform (App / Mobile Web / Desktop Web) (ledger D-032, mined 2026-10-07)

Platform is a presentation mapping over the canonical `order_source` values, decided once in the
ledger (`decisions/DECISIONS.md` D-032) for the cz-dashboard Platform trend tab. Use it verbatim for
any "app vs web" question so chat answers and the dashboard agree.

```sql
select
  last_day(oc.business_date, week(monday)) as week_ending
, case
	when oc.order_source in ('iOS', 'Android') then 'App'
	when oc.order_source = 'Mobile Web' then 'Mobile Web'
	when oc.order_source = 'Web' then 'Desktop Web'
	else 'Other'
  end as platform
, count(*) as orders
, round(sum(oc.net_sales), 2) as net_sales
from `marketing-data-442316`.claude.order_customer oc
where 1=1
and oc.business_date between @start_date and @end_date
and oc.revenue_category = 'Digital'
group by week_ending, platform
order by week_ending, platform
```

Rules that come with it (D-032):

1. **Scope is `revenue_category = 'Digital'`, no `customer_type` filter.** It is a channel metric, so
   online catering on these platforms is counted; App runs about 0.7% above a person-only app count
   (`customer_type = 'person'`). Say which one you are quoting.
2. **`order_source` values are `iOS`, `Android`, `Mobile Web`, `Web`.** The old
   `mobile_web_source` / `web_source` values never existed (see `identity.md`).
3. Last year is **364 days back** (same weekday); daily platform lines leave Sundays out;
   week-to-date compares the same weekdays of the prior week. Every YoY quotes total and comp.
4. `order_source` is blank on digital orders whenever `pulse.orders` stops loading (see
   `incidents_and_gaps.md`, 2026-09-15). Check `countif(oc.revenue_category = 'Digital' and
   oc.order_source is null)` for the window before quoting a platform split.

### DoorDash Free Delivery refund (ledger D-058, steward rule 2026-11-19)

DoorDash reimburses Cafe Zupas a **flat $6.00 per order that redeemed the Free Delivery offer**
(steward confirmed the rate 2026-11-19). The refund is a count of redemptions times $6. It does
**not** use the `Dispatch Delivery Fee` line on the order, the order's net sales, or the tip.

```sql
select
  date_trunc(d.business_date, quarter) as quarter_start
, count(distinct d.brink_order_id) as free_delivery_orders
, count(distinct d.brink_order_id) * 6 as doordash_refund
from `marketing-data-442316`.claude.order_line_discount_detail d
where 1=1
and d.business_date between @start_date and @end_date
and d.discount_description like 'Free Delivery%'
group by quarter_start
order by quarter_start
```

Rules that come with it:

1. **Count distinct `brink_order_id`, not rows.** As of 2026-11-19 rows equal orders (one Free
   Delivery line per order in every 2026 quarter), but distinct orders is the definition and stays
   right if an order ever carries two lines.
2. **`like 'Free Delivery%'`**, so suffixed variants of the offer name are included.
3. **No catering or channel filter.** The offer only redeems on CZ Delivery orders; adding a
   `destination` filter changes nothing today and would hide a mis-tagged redemption.
4. **Quarters are calendar quarters** unless finance asks for fiscal periods; say which.
5. History: the original steward query ran in DBeaver on 2026-09-14 (`count(*) * 6` over the last
   50 days); `admin.job_history` keeps job text from 2026-05-23 on. Anything earlier is gone.
