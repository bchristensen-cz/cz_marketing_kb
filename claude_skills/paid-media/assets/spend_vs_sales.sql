-- Spend next to sales, chain-wide by date (paid-media).
-- Change: @start / @end. Each side is aggregated to the date grain first, then joined; never join row to row.
-- This is a correlation, not attribution: say so, and never divide net sales by spend and call it ROAS.
with media as (
select
ads.business_date as business_date
, round(sum(ads.spend), 2) as spend
from `marketing-data-442316`.claude.ad_spend_daily ads
where 1=1
and ads.business_date between @start and @end
group by ads.business_date
)
, sales as (
select
oc.business_date as business_date
, round(sum(oc.net_sales), 2) as net_sales
from `marketing-data-442316`.claude.order_customer oc
where 1=1
and oc.business_date between @start and @end
and oc.is_catering = false
group by oc.business_date
)
select
m.business_date as business_date
, m.spend as spend
, s.net_sales as net_sales
from media m
  join sales s
    on s.business_date = m.business_date
order by m.business_date
