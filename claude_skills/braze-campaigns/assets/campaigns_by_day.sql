-- campaigns_by_day.sql (braze-campaigns, Pattern 1)
-- answers: which campaigns / canvases ran on which days, on which channels, reaching how many customers.
-- build on: the normalized activity select in sql/braze_campaign_daily_activity.sql, wrapped as cte `activity_norm`
--   (that template already filters event_date and workspace = 'cafe_zupas' in every base table).
-- change: @start_date / @end_date in the template; drop an.event_date from the grain for a lifetime
--   summary per campaign, or add an.channel for a day x campaign x channel matrix.
with activity_norm as (
-- <paste the normalized select from sql/braze_campaign_daily_activity.sql>
)
select
an.event_date
, an.program_type
, an.program_id
, an.program_name
, array_agg(distinct an.channel order by an.channel) as channels_active
, count(distinct an.channel) as channel_count
, count(*) as activity_events
, count(distinct an.external_user_id) as users_reached
from activity_norm an
where 1=1
and an.program_id is not null
group by an.event_date, an.program_type, an.program_id, an.program_name
order by an.event_date, an.program_name
