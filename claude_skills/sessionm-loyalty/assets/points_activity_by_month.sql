-- Points issued vs redeemed vs expired by month and point account. Change: @start / @end (activity_date).
-- NOTE (D-041): points_redeemed here is ALL bitmask-2 debits, label it "redeemed or deducted".
-- For "points redeemed" use sum(pa.points_reward_redeemed); split the rest by pa.debit_class.
select
format_date('%Y-%m', pa.activity_date) as month
, pa.point_account_name
, round(sum(pa.points_issued)) as points_issued
, round(sum(pa.points_redeemed)) as points_redeemed
, round(sum(pa.points_expired)) as points_expired
, count(distinct pa.user_id) as active_members
from `marketing-data-442316`.claude.loyalty_points_activity pa
where 1=1
and pa.activity_date between @start and @end
group by 1,2
order by 1,2
