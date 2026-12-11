-- The order behind a survey (guest-feedback): 18% of surveys carry brink_order_id (receipt QR code).
-- Change: the business_date start. Join allows +/- 1 day on business_date.
select
gf.survey_id
, gf.business_date
, gf.store_name
, gf.rating
, gf.comment
, oc.order_datetime_local
, oc.revenue_category
, oc.net_sales
, oc.mapped_cust_id
from `marketing-data-442316`.claude.guest_feedback gf
join `marketing-data-442316`.claude.order_customer oc
  on oc.brink_order_id = gf.brink_order_id
  and oc.business_date between date_sub(gf.business_date, interval 1 day) and date_add(gf.business_date, interval 1 day)
where 1=1
and gf.business_date >= '2026-10-01'
and gf.brink_order_id is not null
