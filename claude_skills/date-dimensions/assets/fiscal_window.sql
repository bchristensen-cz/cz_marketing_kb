-- Fiscal window -> explicit dates -> fact query (date-dimensions).
-- Answers: sales/orders for a fiscal period (here FY2026 P8), by fiscal week.
-- Change: fsc_year / fsc_period in step 1; paste step 1's start/end into step 2's business_date between.
-- Confirm id/measure columns against data_dictionaries/claude.order_customer.md.

-- step 1: resolve the window (tiny scan, run it first)
select
min(dd.cal_date) as start_date
, max(dd.cal_date) as end_date
from `marketing-data-442316`.claude.date_dim dd
where 1=1
and dd.fsc_year = 2026
and dd.fsc_period = 8
;

-- step 2: query the fact with those literals, joining date_dim only for labels
select
dd.fsc_period
, dd.fsc_week
, min(dd.week_beginning) as week_beginning
, count(distinct oc.brink_order_id) as orders
, round(sum(oc.net_sales), 2) as net_sales
from `marketing-data-442316`.claude.order_customer oc
	join `marketing-data-442316`.claude.date_dim dd
	on dd.cal_date = oc.business_date
where 1=1
and oc.business_date between '2026-07-27' and '2026-08-23'
and oc.store_id not in (1111, 999)
group by 1,2
order by 1,2
