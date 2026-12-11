-- Points expiring per month for the next 6 months, by point account (individual vs catering bucket).
-- State whether is_past_due_not_yet_swept rows are included (they are, here).
select
pe.point_account_name
, format_date('%Y-%m', pe.expires_on) as expiry_month
, count(distinct pe.user_id) as members
, round(sum(pe.points_expiring)) as points_expiring
from `marketing-data-442316`.claude.loyalty_points_expiring pe
where 1=1
and pe.expires_on between current_date('America/Denver')
	and date_add(current_date('America/Denver'), interval 6 month)
group by 1,2
order by 1,2
