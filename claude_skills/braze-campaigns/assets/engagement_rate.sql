-- engagement_rate.sql (braze-campaigns, Pattern 2)
-- answers: campaign engagement rate = distinct engaged users / distinct SENT users per program_id,
--   human-only (headline) and all-events (reconciles to the Braze dashboard) side by side.
-- build on: the normalized engagement select in sql/braze_campaign_engagements.sql, wrapped as cte `engagements_norm`
--   (it carries program_id, channel, engagement_type, is_machine_open, is_suspected_bot_click, is_human).
-- change: @start_date / @end_date; workspace only if catering is explicitly in scope (then keep it in the grain);
--   add channel to sent_base, sent and engaged for a per-channel breakdown;
--   for a delivered denominator swap the send tables for email_delivery / sms_delivery / rcs_delivery
--   and push sends minus pushnotification_bounce, keeping impressions for banner / in-app.
with engagements_norm as (
-- <paste the normalized select from sql/braze_campaign_engagements.sql>
)
, sent_base as (
select
coalesce(nullif(es.campaign_id, ''), es.canvas_id) as program_id
, coalesce(nullif(es.campaign_name, ''), es.canvas_name) as program_name
, es.external_user_id as external_user_id
from `marketing-data-442316`.braze.email_send es
where 1=1
and es.event_date between @start_date and @end_date
and es.workspace = 'cafe_zupas'
union all
select
coalesce(nullif(ps.campaign_id, ''), ps.canvas_id) as program_id
, coalesce(nullif(ps.campaign_name, ''), ps.canvas_name) as program_name
, ps.external_user_id as external_user_id
from `marketing-data-442316`.braze.pushnotification_send ps
where 1=1
and ps.event_date between @start_date and @end_date
and ps.workspace = 'cafe_zupas'
union all
select
coalesce(nullif(ss.campaign_id, ''), ss.canvas_id) as program_id
, coalesce(nullif(ss.campaign_name, ''), ss.canvas_name) as program_name
, ss.external_user_id as external_user_id
from `marketing-data-442316`.braze.sms_send ss
where 1=1
and ss.event_date between @start_date and @end_date
and ss.workspace = 'cafe_zupas'
union all
select
coalesce(nullif(rs.campaign_id, ''), rs.canvas_id) as program_id
, coalesce(nullif(rs.campaign_name, ''), rs.canvas_name) as program_name
, rs.external_user_id as external_user_id
from `marketing-data-442316`.braze.rcs_send rs
where 1=1
and rs.event_date between @start_date and @end_date
and rs.workspace = 'cafe_zupas'
union all
select
coalesce(nullif(cs.campaign_id, ''), cs.canvas_id) as program_id
, coalesce(nullif(cs.campaign_name, ''), cs.canvas_name) as program_name
, cs.external_user_id as external_user_id
from `marketing-data-442316`.braze.contentcard_send cs
where 1=1
and cs.event_date between @start_date and @end_date
and cs.workspace = 'cafe_zupas'
union all
select
coalesce(nullif(bi.campaign_id, ''), bi.canvas_id) as program_id
, coalesce(nullif(bi.campaign_name, ''), bi.canvas_name) as program_name
, bi.external_user_id as external_user_id
from `marketing-data-442316`.braze.banner_impression bi
where 1=1
and bi.event_date between @start_date and @end_date
and bi.workspace = 'cafe_zupas'
union all
select
coalesce(nullif(ii.campaign_id, ''), ii.canvas_id) as program_id
, coalesce(nullif(ii.campaign_name, ''), ii.canvas_name) as program_name
, ii.external_user_id as external_user_id
from `marketing-data-442316`.braze.inappmessage_impression ii
where 1=1
and ii.event_date between @start_date and @end_date
and ii.workspace = 'cafe_zupas'
)
, sent as (
select
sb.program_id
, sb.program_name
, count(distinct sb.external_user_id) as sent_users
from sent_base sb
where 1=1
and sb.program_id is not null
group by sb.program_id, sb.program_name
)
, engaged as (
select
en.program_id
, count(distinct case when en.is_human then en.external_user_id end) as engaged_users_human
, count(distinct en.external_user_id) as engaged_users_all
from engagements_norm en
where 1=1
and en.program_id is not null
group by en.program_id
)
select
s.program_id
, s.program_name
, s.sent_users
, e.engaged_users_human
, e.engaged_users_all
, safe_divide(e.engaged_users_human, s.sent_users) as engagement_rate_human
, safe_divide(e.engaged_users_all, s.sent_users) as engagement_rate_all
from sent s
left join engaged e
on e.program_id = s.program_id
order by s.sent_users desc
