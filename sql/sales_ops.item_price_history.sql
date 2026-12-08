--****************************************************************************************************************************************
-- sales_ops.item_price_history  -  one row per price an item held at a store in a channel, with the dates it held it
-- Scheduled query, weekly, Mondays 07:00 America/Denver. Full-history rebuild every run (create or replace).
--
-- Why it exists: brinkItems only carries TODAY's price, so nothing in the warehouse could say what an item cost last year.
-- The price actually rung is on every sale line (brink.brinkOrderItem.Price), so history is rebuilt from sales.
--
-- Grain: (item_id, store_id, price_channel, price_seq). Channel is part of the grain because Digital and
-- Third_Party menus are priced separately from the POS (measured 2026-11-24 -> 11-30: mixing channels drops the
-- share of item x store cells with one dominant price from 97-99% to 65%).
-- price_channel = order_customer.revenue_category, except Third_Party splits by aggregator (DoorDash / UberEats /
-- GrubHub / Postmates / Google each mark up differently; one Third_Party bucket flipped A -> B -> A 7,316 times) and
-- Other (pre-2023 POS destinations, drive-thru) folds into In-Store so the POS price history is continuous.
--
-- Rule (steward request 2026-12-02): a week (Mon-Sun, house week ending Sunday) QUALIFIES for an item x store x channel
-- when it has >= min_lines priced lines and one price holds >= share_threshold (70%) of them. That price is the week's
-- price. A new row starts when a qualifying week's price differs from the previous qualifying week's price. Weeks that
-- don't qualify (a mid-week change, a handful of overrides, too few sales) carry the prior price forward, they never
-- open or close a row on their own.
--
-- effective_from = the first business date the new price was rung, looking back as far as the previous price's last
-- qualifying week. So a Thursday price change dates to Thursday, not to the following Monday.
-- effective_to = the day before the next price's effective_from; NULL on the current row.
--
-- Lines in scope: brinkOrderItem lines that are not voided/deleted/cleared, not a combo component (components ring $0 and their
-- value is the combo's), Price > 0, and not a fee / tip / gift card / ask-price (open price) item.
-- Stores 1111 and 999 excluded. Only complete weeks (week ending before the run's Monday).
--
-- ponytail: full rebuild weekly (~7 GB). Rows are deterministic so last week's rows come back unchanged plus any new
-- price; switch to an incremental merge only if Brink starts rewriting old lines and history must be frozen.
--****************************************************************************************************************************************

declare share_threshold float64 default 0.70;
declare min_lines int64 default 5;
declare run_week_start date default date_trunc(current_date('America/Denver'), week(monday));

create or replace table `marketing-data-442316`.sales_ops.item_price_history
cluster by item_id, store_id
options(description = 'Item price history from sales: one row per price held by item x store x price_channel. Weekly rebuild, Mondays 07:00 MT. Built by sql/sales_ops.item_price_history.sql in cz_marketing_kb.')
as
with excluded_items as (
select i.Id as item_id
from `marketing-data-442316`.brink.brinkItems i
group by 1
having logical_or(regexp_contains(i.Name, r'(?i)\b(fee|tip)\b'))
	or logical_or(coalesce(i.AskPrice, false))
	or logical_or(coalesce(i.IsGiftCard, false))
)

, sold as (
select
last_day(oc.business_date, week(monday)) as week_ending
, oc.business_date
, oc.store_id
, case oc.revenue_category
		when 'Third_Party' then oc.destination   -- each aggregator carries its own markup
		when 'Other' then 'In-Store'         -- pre-2023 POS destinations ("NOT USED For Here", DT Order)
		else oc.revenue_category end as price_channel
, boi.ItemId as item_id
, round(boi.Price, 2) as price
from `marketing-data-442316`.brink.brinkOrderItem boi
	join `marketing-data-442316`.sales_ops.order_customer oc
	on oc.brink_order_id = boi.orderId
	and oc.business_date < run_week_start
	and oc.store_id not in (1111, 999)
where not coalesce(boi.IsVoided, false)
and not coalesce(boi.IsDeleted, false)
and not coalesce(boi.IsCleared, false)   -- same line filter as the order marts
and boi.CompositeOrderItemId is null
and boi.Price > 0
and boi.ItemId not in (select item_id from excluded_items)
)

, price_week as (
select
week_ending
, store_id
, price_channel
, item_id
, price
, count(*) as lines_at_price
, min(business_date) as first_date_at_price
, sum(count(*)) over(partition by week_ending, store_id, price_channel, item_id) as lines_week
from sold
group by 1, 2, 3, 4, 5
)

, qualified_week as (
select
*
, lines_at_price / lines_week as price_share
from price_week
where lines_week >= min_lines
and lines_at_price / lines_week >= share_threshold   -- >= 0.70 means at most one price per cell-week
)

, runs as (
select
*
, sum(is_new_price) over(partition by item_id, store_id, price_channel order by week_ending) as price_seq
from (
	select
	*
	, if(price = lag(price) over(partition by item_id, store_id, price_channel order by week_ending), 0, 1) as is_new_price
	from qualified_week
	)
)

, run_summary as (
select
item_id
, store_id
, price_channel
, price_seq
, any_value(price) as price
, min(week_ending) as first_qualified_week_ending
, max(week_ending) as last_qualified_week_ending
, count(*) as qualified_weeks
, sum(lines_at_price) as lines_at_price
, round(sum(lines_at_price) / sum(lines_week), 4) as price_share
from runs
group by 1, 2, 3, 4
)

, bounded as (
select
r.*
, lag(r.price) over(c) as prior_price
, lag(r.last_qualified_week_ending) over(c) as prior_last_qualified_week_ending
, lead(r.price_seq) over(c) is null as is_current
from run_summary r
window c as (partition by r.item_id, r.store_id, r.price_channel order by r.price_seq)
)

, dated as (
select
b.*
, min(pw.first_date_at_price) as effective_from
from bounded b
	join price_week pw
	on pw.item_id = b.item_id
	and pw.store_id = b.store_id
	and pw.price_channel = b.price_channel
	and pw.price = b.price
	and pw.week_ending <= b.first_qualified_week_ending
	and pw.week_ending >= coalesce(b.prior_last_qualified_week_ending, date '2018-08-01')
group by
b.item_id, b.store_id, b.price_channel, b.price_seq, b.price, b.first_qualified_week_ending
, b.last_qualified_week_ending, b.qualified_weeks, b.lines_at_price, b.price_share
, b.prior_price, b.prior_last_qualified_week_ending, b.is_current
)

, clamped as (
-- an A -> B -> A flap can find the second A rung inside B's only week, before B's own first date; keep ranges ordered
select
* replace(greatest(effective_from, coalesce(date_add(prior_from, interval 1 day), effective_from)) as effective_from)
from (
	select
	*
	, lag(effective_from) over(partition by item_id, store_id, price_channel order by price_seq) as prior_from
	from dated
	)
)

select
d.item_id
, i.item_name
, i.item_size
, d.store_id
, s.store_name
, d.price_channel
, d.price_seq
, d.price
, d.prior_price
, round(d.price - d.prior_price, 2) as price_change
, round(safe_divide(d.price - d.prior_price, d.prior_price), 4) as price_change_pct
, d.effective_from
, date_sub(lead(d.effective_from) over(partition by d.item_id, d.store_id, d.price_channel order by d.price_seq), interval 1 day) as effective_to
, d.is_current   -- latest row in the cell, NOT necessarily selling now
, d.last_qualified_week_ending = date_sub(run_week_start, interval 1 day) as is_active   -- held this price in the last complete week
, d.first_qualified_week_ending
, d.last_qualified_week_ending
, d.qualified_weeks
, d.lines_at_price
, d.price_share
, share_threshold as share_threshold
, min_lines as min_lines
, current_timestamp() as built_at
from clamped d
	left join `marketing-data-442316`.sales_ops.items i
	on i.item_id = d.item_id
		left join `marketing-data-442316`.sales_ops.store_info s
		on s.store_id = d.store_id
;


--****************************************************************************************************************************************
-- sales_ops.try2_component_price  -  what a soup / sandwich / salad / bowl is worth INSIDE a Try 2 Combo, per week, chain-wide
-- Second statement of the same weekly script (runs after item_price_history, which it reads for the combo price).
--
-- Why it exists (steward request 2026-12-08): Brink rings every Try 2 component at $0 (0 of ~600K in-store component
-- lines priced, 2026-11-09 -> 12-06), so item_price_history has no in-combo price. The in-combo value only exists as the
-- order_marts try2_alloc split (combo price pooled, premium upcharge kept on its entree, rest split by regular price),
-- stored on order_lines.item_gross_sales. It depends on the partner item, so it is a DISTRIBUTION, not a price:
-- publish average + p10 / median / p90, never call it a rung price.
--
-- Grain: (week_ending, item_id, price_channel). Chain-wide on purpose: store grain is 2.28M rows (8x item_price_history)
-- for prices that are uniform across stores. Catering excluded on both sides. Stores 1111 / 999 excluded.
-- Standalone side = the same item sold alone in the same week and channel, for the side-by-side.
--****************************************************************************************************************************************

create or replace table `marketing-data-442316`.sales_ops.try2_component_price
cluster by item_id
options(description = 'Value of a Try 2 Combo component (allocated, not rung) vs the same item sold alone, per week x item x price channel, chain-wide. Weekly rebuild, Mondays 07:00 MT, second statement of sql/sales_ops.item_price_history.sql in cz_marketing_kb.')
as
with lines as (
select
last_day(ol.business_date, week(monday)) as week_ending
, ol.item_id
, case oc.revenue_category   -- same channel rule as item_price_history above
		when 'Third_Party' then oc.destination
		when 'Other' then 'In-Store'
		else oc.revenue_category end as price_channel
, ol.parent_rev_center_name = 'Try 2 Combo' as in_try2
, ol.item_gross_sales
, ol.qty
from `marketing-data-442316`.sales_ops.order_lines ol
	join `marketing-data-442316`.sales_ops.order_customer oc
	on oc.brink_order_id = ol.brink_order_id
	and oc.business_date = ol.business_date
	and oc.business_date < run_week_start
	and not oc.is_catering
where ol.business_date < run_week_start
and ol.store_id not in (1111, 999)
and ol.rev_center_name in ('Salads', 'Sandwiches', 'Soups', 'Bowls')
and (
	(ol.parent_rev_center_name = 'Try 2 Combo' and ol.line_item_type in ('item', 'modifier'))   -- digital sends entrees as modifiers
	or (ol.parent_rev_center_name <> 'Try 2 Combo' and ol.line_item_type = 'item' and ol.composite_item_id is null)   -- sold alone
	)
)

, wk as (
select
week_ending
, item_id
, price_channel
, sum(if(in_try2, qty, 0)) as try2_units
, round(safe_divide(sum(if(in_try2, item_gross_sales, 0)), sum(if(in_try2, qty, 0))), 2) as try2_avg_value
, approx_quantiles(if(in_try2, safe_divide(item_gross_sales, qty), null), 10) as q
, sum(if(not in_try2, qty, 0)) as standalone_units
, round(safe_divide(sum(if(not in_try2, item_gross_sales, 0)), sum(if(not in_try2, qty, 0))), 2) as standalone_avg_price
from lines
group by 1, 2, 3
having sum(if(in_try2, qty, 0)) > 0
)

, combo_price as (  -- most common Try 2 header price across stores that week, any header id (POS and digital headers carry the same price)
select
w.week_ending
, h.price_channel
, approx_top_count(h.price, 1)[offset(0)].value as combo_price
from (select distinct week_ending from wk) w
	join `marketing-data-442316`.sales_ops.item_price_history h
	on h.item_name = 'Try 2 Combo'
	and w.week_ending between h.effective_from and coalesce(h.effective_to, date '9999-12-31')
group by 1, 2
)

select
w.week_ending
, w.item_id
, i.item_name
, i.item_size
, i.rev_center_name
, w.price_channel
, cp.combo_price
, w.try2_units
, w.try2_avg_value
, round(w.q[offset(1)], 2) as try2_p10_value
, round(w.q[offset(5)], 2) as try2_median_value
, round(w.q[offset(9)], 2) as try2_p90_value
, w.standalone_units
, w.standalone_avg_price
, round(safe_divide(w.try2_avg_value - w.standalone_avg_price, w.standalone_avg_price), 4) as try2_vs_standalone_pct
, current_timestamp() as built_at
from wk w
	left join `marketing-data-442316`.sales_ops.items i
	on i.item_id = w.item_id
	left join combo_price cp
	on cp.week_ending = w.week_ending
	and cp.price_channel = w.price_channel
;
