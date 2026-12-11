-- Loyalty signups per week (registered_date) and the share that never placed a non-catering order.
-- Change: @start / @end. Newest weeks are right-censored: truncate to weeks with full exposure and say which.
-- Call it "loyalty signups", not the Pulse contact roster. ~0.1 GiB.
with signups as (
select
lu.sm_external_user_id as cust_id
, date_trunc(lu.registered_date, week(monday)) as wk
from `marketing-data-442316`.claude.loyalty_user lu
where 1=1
and lu.registered_date between @start and @end
and lu.sm_external_user_id is not null
and lu.is_cater_email = false
)
, ordered as (
select distinct oc.mapped_cust_id as cust_id
from `marketing-data-442316`.claude.order_customer oc
where 1=1
and oc.business_date between @start and current_date('America/Denver')
and oc.mapped_cust_id is not null
and oc.customer_type = 'person'
and oc.is_catering = false
)
select
s.wk as week_start
, count(*) as signups
, countif(o.cust_id is null) as never_ordered
, round(100 * countif(o.cust_id is null) / count(*), 1) as pct_never_ordered
from signups s
	left join ordered o
	on o.cust_id = s.cust_id
group by 1
order by 1
