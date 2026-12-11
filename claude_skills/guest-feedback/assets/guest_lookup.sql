-- Everything one guest has told us (guest-feedback). Change: the email literal. The view holds only the hash;
-- hash ONE address in the query, never paste a list. By phone: gf.phone_hash = to_hex(sha256('1' || regexp_replace(phone, r'\D', ''))).
declare email string default 'guest@example.com';

select
gf.business_date
, gf.store_name
, gf.feedback_type
, gf.questionnaire
, gf.request_type
, gf.rating
, gf.comment
, gf.incident_status
, gf.incident_messaged_at_utc
, gf.brink_order_id
from `marketing-data-442316`.claude.guest_feedback gf
where 1=1
and gf.business_date >= date_sub(current_date('America/Denver'), interval 2 year)
and gf.email_hash = to_hex(sha256(lower(trim(email))))
order by gf.business_date desc
