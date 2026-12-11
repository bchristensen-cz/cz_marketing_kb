-- Distinct members per campaign who earned an achievement or were awarded a reward (rule_evaluated noise excluded).
-- Change: @start / @end. The create_date bound is REQUIRED (1.4B-row source, partitioned on create_date).
select
cp.campaign_name
, cp.campaign_type
, cp.action_category
, count(distinct cp.user_id) as members
from `marketing-data-442316`.claude.loyalty_campaign_participation cp
where 1=1
and cp.create_date between @start and @end
and cp.action_category in ('achievement_earned','reward_awarded')
group by 1,2,3
order by members desc
