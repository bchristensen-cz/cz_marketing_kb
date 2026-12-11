-- Open (unredeemed, still redeemable) offers for one root offer, at face value. Change: @root_offer_id.
-- Face value is MAXIMUM exposure, not expected cost: always return the offer's trailing redemption rate
-- beside it (offer_redemption_split.sql, same root_offer_id, prior monthly cohorts) and state which you report.
-- upper() on root_offer_id because its case varies by source.
select
ou.offer_name
, ou.offer_kind
, ou.discount_amount
, count(*) as open_offers
, round(sum(ou.discount_amount), 2) as face_value
, max(ou.redemption_end_date) as last_window_close
from `marketing-data-442316`.claude.loyalty_offer_usage ou
where 1=1
and ou.issued_date > date_sub(current_date('America/Denver'), interval 90 day)
and upper(ou.root_offer_id) = upper(@root_offer_id)
and ou.redemption_end_date >= current_date('America/Denver')
and not ou.is_redeemed
and not ou.is_bulk_provisioned_2023
group by 1,2,3
