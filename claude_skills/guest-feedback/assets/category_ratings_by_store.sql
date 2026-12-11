-- Category ratings by store, experience surveys only (guest-feedback).
-- Change: the business_date window. Snapshots exist only from 2025-11-12.
select
gf.store_name
, sn.category
, count(*) as answers
, round(avg(sn.rating), 2) as avg_rating
, round(countif(sn.rating <= 2) / count(*), 3) as negative_share
from `marketing-data-442316`.claude.guest_feedback_snapshots sn
join `marketing-data-442316`.claude.guest_feedback gf
  on gf.survey_id = sn.survey_id
  and gf.business_date = sn.business_date
where 1=1
and sn.business_date between '2026-09-01' and '2026-09-30'
group by 1, 2
order by 1, 2
