-- Cents per point by redemption path: reward_store (points_purchase offers) vs in_cart. Never blend.
-- Change: @start / @end; the redeem window and the POS window must be the same dates.
-- Say the 6-month issued_date lookback (drops rewards bought earlier and redeemed in the window).
-- Fiscal year = Oct 1 -> Sep 30 (steward window); say so.
with sm as (
select
upper(ou.root_offer_id) as root_offer_id
, round(sum(ou.points_spent)) as points_spent
, count(*) as redemptions
from `marketing-data-442316`.claude.loyalty_offer_usage ou
where 1=1
and ou.issued_date between date_sub(@start, interval 6 month) and @end
and ou.redeem_date between @start and @end
and ou.is_redeemed
and ou.offer_kind = 'points_purchase'
and not ou.is_bulk_provisioned_2023
group by 1
)
, pos as (
select
upper(dd.root_offer_id) as root_offer_id
, round(sum(dd.discount_amount), 2) as discount_amount
from `marketing-data-442316`.claude.order_line_discount_detail dd
where 1=1
and dd.business_date between @start and @end
and dd.discount_type = 'Reward Redemption'
group by 1
)
, in_cart as (
select
round(sum(dd.discount_amount), 2) as discount_amount
, sum(dd.points) as points
from `marketing-data-442316`.claude.order_line_discount_detail dd
where 1=1
and dd.business_date between @start and @end
and dd.discount_type = 'In-cart Points Redemption'
)
select
'reward_store' as path
, sum(sm.points_spent) as points
, round(sum(pos.discount_amount), 2) as discount_amount
, round(safe_divide(abs(sum(pos.discount_amount)), sum(sm.points_spent)) * 100, 3) as cents_per_point
from sm
	left join pos
	on pos.root_offer_id = sm.root_offer_id
union all
select
'in_cart'
, ic.points
, ic.discount_amount
, round(safe_divide(abs(ic.discount_amount), ic.points) * 100, 3)
from in_cart ic
