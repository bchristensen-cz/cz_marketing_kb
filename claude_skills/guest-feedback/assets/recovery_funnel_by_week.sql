-- Recovery funnel by week from guest_feedback_daily, rates after summing (guest-feedback).
-- Change: the business_date start. Weighted experience rating needs the survey view:
-- avg(rating) where feedback_type = 'experience survey'.
select
d.week_ending
, sum(d.surveys) as surveys
, sum(d.incidents) as incidents
, round(sum(d.incidents_replied) / sum(d.incidents), 3) as reply_rate
, round(sum(d.incidents_recovered) / sum(d.incidents), 3) as recovery_rate
, round(avg(d.avg_experience_rating), 2) as avg_experience_rating_unweighted
from `marketing-data-442316`.claude.guest_feedback_daily d
where 1=1
and d.business_date >= '2026-07-01'
group by 1
order by 1
