-- Orders and net sales per loyalty program (individual / catering), loyalty -> order join.
-- Change: @start / @end (business_date). Orders are aggregated to one row per member BEFORE the loyalty join.
-- Join key sm_external_user_id matches claude.order_customer.sm_external_user_id 100%.
with member_orders as (
select
oc.sm_external_user_id
, count(*) as orders
, sum(oc.net_sales) as net_sales
from `marketing-data-442316`.claude.order_customer oc
where 1=1
and oc.business_date between @start and @end
and oc.customer_type = 'person'
and oc.sm_external_user_id is not null
group by 1
)
select
lu.member_program
, count(*) as members
, sum(mo.orders) as orders
, round(sum(mo.net_sales), 2) as net_sales
from `marketing-data-442316`.claude.loyalty_user lu
	join member_orders mo
	on mo.sm_external_user_id = lu.sm_external_user_id
where 1=1
group by 1
