-- sales_ops.doordash_transactions
--
-- DoorDash merchant transaction detail (what DoorDash charged and paid per order and per fee), one row per
-- source row of brink.DoorDashTransactionDetail, mapped to Brink store ids and, from 2024-09, to the
-- Pulse / Brink order. Built 2026-12-16 (steward request, after wbeaman@ read the raw table to reconcile
-- third-party economics; also the source the POS-vs-portal basis in task 1221168672513898 needs).
--
-- !! SOURCE FEED IS BROKEN (found 2026-12-16): brink.DoorDashTransactionDetail is complete only through
--    2026-05-02, has 2026-07-20..07-28, and nothing after 2026-07-29 (table last modified 2026-07-30).
--    brink.DoorDashPayOutSummary has the same gaps. This mart rebuilds daily so it fills in as soon as the
--    loader is fixed. See data_dictionaries/sales_ops.doordash_transactions.md.
--
-- Rules (all measured 2026-12-16):
-- * Store: StoreId is the DoorDash store id; map through brink.DoorDashBrinkStoreMapping (DDStoreId ->
--   BrinkStoreId), 88 of 88 present but Fort Apache Rd (41418705) has a NULL BrinkStoreId, so the store its
--   linked orders rang at (189) fills in. MerchantStoreId is NULL on 38% of rows and wrong on 27 stores: not used.
-- * Order link: MerchantDeliveryId = pulse.orders id (99.85% match on a 2025-10 week). It is a UUID from
--   another system before ~2024-09, so those rows have no pulse_order_id.
-- * Subtotal in the source means different things by type (ad-fee rows carry -fee, pre-2025 error charges
--   and adjustments carry the amount). It is kept only on DELIVERY rows here.
-- * net_payout = Credit - Debit. Summed over a payout's local-date window it lands at 98.7% of
--   DoorDashPayOutSummary.NetPayout (Oct 2025): good for fee and commission analysis, not a bank ledger.
-- * 5 exact duplicate source rows are dropped. Ad fees were recorded twice for 664 orders ($3,459) during
--   the 2024-07-06..07-09 STORE_PAYMENT_AD_FEE -> AD_FEE rename: the STORE_PAYMENT_AD_FEE copy is flagged.
--
-- Scheduled query 'sales_ops doordash_transactions', every day 14:25 UTC (07:25 MST / 08:25 MDT), after the
-- 12:00 UTC order-mart reload. Full rebuild, ~4 GB a run. Exposed to standard users as claude.doordash_transactions.

create or replace table `marketing-data-442316`.sales_ops.doordash_transactions
partition by transaction_date
cluster by store_id, transaction_type
as

with src as (
select
  t.*
from `marketing-data-442316`.brink.DoorDashTransactionDetail t
where 1=1
qualify row_number() over (partition by to_json_string((select as struct t.* except(Id))) order by t.Id) = 1
)

, store_map as (
select
  m.DDStoreId as doordash_store_id
, any_value(m.BrinkStoreId) as store_id
from `marketing-data-442316`.brink.DoorDashBrinkStoreMapping m
group by 1
)

, oc as (
select
  o.pulse_order_id
, o.brink_order_id
, o.business_date
, o.store_id
from `marketing-data-442316`.sales_ops.order_customer o
where 1=1
and o.business_date >= '2024-01-01'
and o.pulse_order_id is not null
qualify row_number() over (partition by o.pulse_order_id order by o.business_date, o.brink_order_id) = 1
)

-- Fallback for DoorDash stores whose mapping row has a NULL BrinkStoreId (Fort Apache Rd 41418705 -> 189,
-- 2026-03): the Brink store most of that DoorDash store's linked orders rang at.
, store_from_orders as (
select
  s.StoreId as doordash_store_id
, approx_top_count(oc.store_id, 1)[offset(0)].value as store_id
from src s
	join oc
	on oc.pulse_order_id = safe_cast(s.MerchantDeliveryId as int64)
group by 1
)

, ad_fee_orders as (
select distinct
  upper(s.DoordashOrderId) as doordash_order_id
from src s
where 1=1
and s.TransactionType = 'AD_FEE'
)

select
  date(s.TransactionDateLocal) as transaction_date
, s.TransactionTimestampLocal as transaction_timestamp_local
, timestamp(s.TransactionTimestampUtc) as transaction_timestamp_utc
, coalesce(sm.store_id, so.store_id) as store_id
, s.StoreId as doordash_store_id
, s.StoreName as doordash_store_name
, s.TransactionType as transaction_type
, case
	when s.TransactionType = 'DELIVERY' then 'order'
	when s.TransactionType in ('AD_FEE', 'STORE_PAYMENT_AD_FEE') then 'ad_fee'
	when s.TransactionType = 'ERROR_CHARGE' then 'error_charge'
	when s.TransactionType = 'ADJUSTMENT' then 'adjustment'
	when s.TransactionType like '%FREE_TRIAL' then 'free_trial_credit'
	else 'other'
  end as transaction_category
, trim(s.FinalOrderStatus) as final_order_status
, starts_with(ifnull(s.FinalOrderStatus, ''), 'Cancelled') as is_cancelled
, s.TransactionType = 'STORE_PAYMENT_AD_FEE' and a.doordash_order_id is not null as is_ad_fee_cutover_duplicate
, upper(s.DoordashOrderId) as doordash_order_id
, s.Transaction_ID as transaction_id
, s.DoordashTransactionId as doordash_transaction_id
, safe_cast(s.MerchantDeliveryId as int64) as pulse_order_id
, oc.brink_order_id
, oc.business_date
, s.Description as description
, if(s.TransactionType = 'DELIVERY', s.Subtotal, null) as subtotal
, s.TaxSubtotal as tax_subtotal
, s.Commission as commission
, s.CommissionTax as commission_tax
, s.MarkettingFee as marketing_fee
, s.MerchantFundedSubtotalDiscountAmount as merchant_funded_discount
, s.DoordashFundedSubtotalDiscountAmount as doordash_funded_discount
, s.TaxRemittedByDoordashToState as tax_remitted_by_doordash
, s.SubtotalForTax as subtotal_for_tax
, s.ConsumerDeliveryFee as consumer_delivery_fee
, s.ConsumerServiceFee as consumer_service_fee
, s.ConsumerSmallOrderFee as consumer_small_order_fee
, s.ConsumerLegislativeFee as consumer_legislative_fee
, s.ConsumerTip as consumer_tip
, s.Tips as tips
, s.Credit as credit
, s.Debit as debit
, ifnull(s.Credit, 0) - ifnull(s.Debit, 0) as net_payout
, date(s.PayoutDate) as payout_date
, s.PayoutId as payout_id
, current_timestamp() as built_at
from src s
	left join store_map sm
	on sm.doordash_store_id = s.StoreId
	left join store_from_orders so
	on so.doordash_store_id = s.StoreId
	left join oc
	on oc.pulse_order_id = safe_cast(s.MerchantDeliveryId as int64)
	left join ad_fee_orders a
	on a.doordash_order_id = upper(s.DoordashOrderId)
;
