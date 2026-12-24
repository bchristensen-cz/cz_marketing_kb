-- sales_ops.doordash_transactions
--
-- DoorDash merchant transaction detail (what DoorDash charged and paid per order and per fee), one row per
-- source row of doordash.transaction_detail, mapped to Brink store ids and, from 2024-09, to the
-- Pulse / Brink order. Built 2026-12-16 (steward request, after wbeaman@ read the raw table to reconcile
-- third-party economics; also the source the POS-vs-portal basis in task 1221168672513898 needs).
--
-- Source changed 2026-12-24: brink.DoorDashTransactionDetail stopped in 2026-05 and was dropped 2026-12-19. Its
-- replacement doordash.transaction_detail is loaded daily ~15:03 UTC, about two days behind, history from 2021-02-20.
-- !! The new loader merges on doordash_transaction_id, which collapsed 6,083 rows holding the placeholder
--    'PENDING' (2021-07..2024-07, $111K net payout, mostly 2023-08) into one. They are read back from
--    doordash.transaction_detail_backup: this build FAILS if that table is dropped before the rows are
--    restored to transaction_detail. union distinct keeps it correct once they are.
--
-- Rules (measured 2026-12-16 on the old source unless dated):
-- * Store: StoreId is the DoorDash store id; map through brink.DoorDashBrinkStoreMapping (DDStoreId ->
--   BrinkStoreId). 7 of 94 stores have no Brink id there (189, 191, 192, 196, 197, 198, 199 on 2026-12-24), so the
--   store their linked orders rang at fills in. MerchantStoreId is NULL on 38% of rows and wrong on 27 stores: not used.
-- * Order link: MerchantDeliveryId = pulse.orders id (99.85% match on a 2025-10 week). It is a UUID from
--   another system before ~2024-09, so those rows have no pulse_order_id.
-- * Subtotal in the source means different things by type (ad-fee rows carry -fee, pre-2025 error charges
--   and adjustments carry the amount). It is kept only on DELIVERY rows here.
-- * net_payout = Credit - Debit. Summed over a payout's local-date window it lands at 98.7% of
--   DoorDashPayOutSummary.NetPayout (Oct 2025): good for fee and commission analysis, not a bank ledger.
-- * Ad fees recorded twice around the 2024-07 STORE_PAYMENT_AD_FEE -> AD_FEE rename are now single rows in the
--   source (one row per id); the 4 left from 2023 are still flagged is_ad_fee_cutover_duplicate.
--
-- Scheduled query 'sales_ops doordash_transactions', every day 15:30 UTC (08:30 MST / 09:30 MDT), after the
-- ~15:03 UTC source load. Full rebuild, ~6 GB a run. Exposed to standard users as claude.doordash_transactions.

create or replace table `marketing-data-442316`.sales_ops.doordash_transactions
partition by transaction_date
cluster by store_id, transaction_type
as

with raw as (
select
  *
from `marketing-data-442316`.doordash.transaction_detail
union distinct
select
  *
from `marketing-data-442316`.doordash.transaction_detail_backup
where 1=1
and doordash_transaction_id = 'PENDING'
)

, src as (
select
  r.timestamp_local_date as TransactionDateLocal
, r.timestamp_local_time as TransactionTimestampLocal
, r.timestamp_utc_time as TransactionTimestampUtc
, r.store_id as StoreId
, r.store_name as StoreName
, r.transaction_type as TransactionType
, r.final_order_status as FinalOrderStatus
, r.doordash_order_id as DoordashOrderId
, r.transaction_id as Transaction_ID
, r.doordash_transaction_id as DoordashTransactionId
, r.merchant_delivery_id as MerchantDeliveryId
, r.description as Description
, r.subtotal as Subtotal
, r.tax_subtotal as TaxSubtotal
, r.commission as Commission
, r.commission_tax as CommissionTax
, r.marketing_fee as MarkettingFee
, r.merchant_funded_subtotal_discount_amount as MerchantFundedSubtotalDiscountAmount
, r.doordash_funded_subtotal_discount_amount as DoordashFundedSubtotalDiscountAmount
, r.tax_remitted_by_doordash_to_state as TaxRemittedByDoordashToState
, r.subtotal_for_tax as SubtotalForTax
, r.consumer_delivery_fee as ConsumerDeliveryFee
, r.consumer_service_fee as ConsumerServiceFee
, r.consumer_small_order_fee as ConsumerSmallOrderFee
, r.consumer_legislative_fee as ConsumerLegislativeFee
, r.consumer_tip as ConsumerTip
, r.tips as Tips
, r.credit as Credit
, r.debit as Debit
, r.payout_date as PayoutDate
, r.payout_id as PayoutId
from raw r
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

-- Fallback for DoorDash stores with no Brink id in the mapping (stores opened since 2026-03): the Brink store most of that DoorDash store's linked orders rang at.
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
