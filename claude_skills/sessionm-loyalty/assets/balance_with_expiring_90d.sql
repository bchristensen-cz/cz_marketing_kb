-- Current balance per member and point account, with points expiring in the next 90 days.
-- Joins on member + account (user_id, point_account_name). Change: the 90-day window.
select
lb.user_id
, lb.current_balance
, sum(le.points_expiring) as expiring_next_90d
from `marketing-data-442316`.claude.loyalty_points_balance lb
	left join `marketing-data-442316`.claude.loyalty_points_expiring le
	on le.user_id = lb.user_id
	and le.point_account_name = lb.point_account_name
	and le.expires_on between current_date('America/Denver')
		and date_add(current_date('America/Denver'), interval 90 day)
where 1=1
and lb.current_balance > 0
group by 1,2
