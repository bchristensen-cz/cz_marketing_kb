-- Open complaints at a store this week (what a rep or GM should work) (guest-feedback).
-- Change: store_id (Brink id; Tattle 91/92/96/97/99 are not yet remapped).
select
gf.business_date
, gf.created_at_local
, gf.feedback_type
, gf.request_type
, gf.rating
, gf.comment
, gf.has_email
, gf.has_phone
from `marketing-data-442316`.claude.guest_feedback gf
where 1=1
and gf.business_date >= date_sub(current_date('America/Denver'), interval 7 day)
and gf.store_id = 123
and gf.incident_status = 'open'
order by gf.created_at_local
