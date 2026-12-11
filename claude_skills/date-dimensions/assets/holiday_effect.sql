-- Holiday effect: net sales per trading day by holiday label vs ordinary days (date-dimensions).
-- Change: @start / @end (resolve to literals first). Normalize per day: a "weekend" label covers 2 days.
-- Sunday-dated labels (Easter, C5 - Sunday) are closed days: an empty group there is correct, not missing data.
select
ifnull(dd.holiday, '(ordinary day)') as day_kind
, count(distinct oc.business_date) as days
, round(sum(oc.net_sales) / count(distinct oc.business_date), 0) as net_sales_per_day
from `marketing-data-442316`.claude.order_customer oc
	join `marketing-data-442316`.claude.date_dim dd
	on dd.cal_date = oc.business_date
where 1=1
and oc.business_date between @start and @end
and oc.store_id not in (1111, 999)
group by 1
order by net_sales_per_day desc
