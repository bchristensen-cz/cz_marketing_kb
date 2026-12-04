create or replace table `marketing-data-442316`.sales_ops.order_payment_tender
partition by business_date
cluster by store_id, primary_tender
as

with pulse_payments as (
select
  op.order_id as pulse_order_id
, coalesce(sop.digital_payment_medium_name, sop.network, t.name) as pulse_tender
, sum(op.amount) as pulse_payment_amount
from `marketing-data-442316`.pulse.order_payments op
	left join `marketing-data-442316`.pulse.stripe_order_payments sop
	on sop.order_payment_id = op.id
	and ifnull(sop.status, 'unknown') = 'succeeded'
	and sop.deleted_at is null
		left join `marketing-data-442316`.pulse.tenders t
		on t.id = op.tender_id
where 1=1
and op.order_id is not null
and ifnull(op.is_processed, 0) = 1
and ifnull(op.is_cancelled, 0) = 0
and ifnull(op.is_failed, 0) = 0
and ifnull(op.is_refund, 0) = 0
and ifnull(op.is_removed, 0) = 0
and op.deleted_at is null
group by 1, 2
)

, pulse_tenders as (
select
  p.pulse_order_id
, string_agg(lower(ifnull(p.pulse_tender, 'unknown')), ', ' order by p.pulse_payment_amount desc) as pulse_tender_names
, array_agg(
    struct(
      lower(ifnull(p.pulse_tender, 'unknown')) as tender
    , cast(p.pulse_payment_amount as numeric) as amount
    )
    order by p.pulse_payment_amount desc
  ) as pulse_tenders_array
, count(*) as pulse_tender_count
, sum(p.pulse_payment_amount) as pulse_payment_amount
from pulse_payments p
group by 1
)

, oc_base as (
select
  oc.brink_order_id
, oc.pulse_order_id
, oc.business_date
, oc.store_id
, oc.net_sales
, oc.total_discount_amount
--, oc.total_promotions_amount
from `marketing-data-442316`.sales_ops.order_customer oc
where 1=1
and oc.business_date >= date_trunc(date_sub(current_date, interval 3 year), year)
and oc.store_id not in (1111, 999)
)

, brink_payments as (
select
  b.brink_order_id
, case
    when lower(t.Name) = 'american express' then 'amex'
    when t.TenderType = 'Cash' then 'cash'
    when lower(t.Name) = 'house account' then 'house_account'
    else t.Name
  end as brink_tender
, sum(p.Amount) as payment_amount
, sum(p.TipAmount) as tip_amount
, sum(p.Change) as change_amount
from oc_base b
	join `marketing-data-442316`.brink.brinkOrderPayment p
	on p.orderId = b.brink_order_id
	and ifnull(p.isDeleted, false) = false
	and p.BusinessDate >= date_trunc(date_sub(current_date, interval 3 year), year)
		left join `marketing-data-442316`.brink.brinkTenders t
		on t.Id = p.TenderId
		and t.StoreID = b.store_id
group by 1, 2
)

, brink_tenders as (
select
  bp.brink_order_id
, string_agg(ifnull(bp.brink_tender, 'unknown'), ', ' order by bp.payment_amount desc) as brink_tender_names
, array_agg(
    struct(
      lower(ifnull(bp.brink_tender, 'unknown')) as tender
    , cast(bp.payment_amount as numeric) as amount
    )
    order by bp.payment_amount desc
  ) as brink_tenders_array
, count(*) as brink_tender_count
, sum(bp.payment_amount) as total_payment_amount
, sum(bp.tip_amount) as total_tip_amount
, sum(bp.change_amount) as total_change
from brink_payments bp
group by 1
)

select
  b.brink_order_id
, b.pulse_order_id
, b.business_date
, b.store_id
, lower(coalesce(
    pt.pulse_tender_names
  , bt.brink_tender_names
  , case when ifnull(b.total_discount_amount, 0) <> 0 and ifnull(b.net_sales, 0) < 1 then 'discount' end
  , 'no_payment'
  )) as payment_tender
, coalesce(pt.pulse_tenders_array, bt.brink_tenders_array, [])[safe_offset(0)].tender as primary_tender
, coalesce(pt.pulse_tenders_array, bt.brink_tenders_array, []) as tenders
, case
    when pt.pulse_order_id is not null then pt.pulse_tender_count
    when bt.brink_order_id is not null then bt.brink_tender_count
    else 0
  end as tender_count
, bt.total_payment_amount
from oc_base b
	left join pulse_tenders pt
	on pt.pulse_order_id = b.pulse_order_id
		left join brink_tenders bt
		on bt.brink_order_id = b.brink_order_id







