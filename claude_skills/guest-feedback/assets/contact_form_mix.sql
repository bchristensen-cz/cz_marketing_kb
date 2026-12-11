-- What the contact forms are about: request mix over a window (guest-feedback).
-- Change: the business_date window. avg_rating here is complaint intake, not satisfaction.
select
gf.questionnaire
, gf.request_type
, count(*) as surveys
, round(avg(gf.rating), 2) as avg_rating
, countif(gf.incident_messaged) as replied
from `marketing-data-442316`.claude.guest_feedback gf
where 1=1
and gf.business_date between '2026-09-01' and '2026-09-30'
and gf.feedback_type = 'contact form'
group by 1, 2
order by surveys desc
