-- Offer issue and redemption counts and rate per offer, split by offer_kind (never blend the two kinds).
-- Change: @start / @end (issued_date). Excludes the 2023 bulk-provisioning artifact.
select
ou.offer_kind
, ou.offer_name
, ou.points_required
, count(*) as times_issued
, countif(ou.is_redeemed) as times_redeemed
, round(100 * countif(ou.is_redeemed) / count(*), 1) as redemption_rate_pct
, countif(ou.is_expired_unredeemed) as expired_unredeemed
from `marketing-data-442316`.claude.loyalty_offer_usage ou
where 1=1
and ou.issued_date between @start and @end
and not ou.is_bulk_provisioned_2023
group by 1,2,3
order by times_redeemed desc
