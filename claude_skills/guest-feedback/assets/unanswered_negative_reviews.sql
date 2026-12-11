-- Unanswered negative public reviews, last 14 days (guest-feedback).
-- Change: the interval. Review text exists for Google and Grubhub only.
select
r.business_date
, r.store_name
, r.provider
, r.rating
, r.reviewer
, r.review_text
, r.url
from `marketing-data-442316`.claude.online_reviews r
where 1=1
and r.business_date >= date_sub(current_date('America/Denver'), interval 14 day)
and r.is_negative
and not r.has_response
order by r.business_date desc
