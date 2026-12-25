-- Build script: `marketing-data-442316.braze.bz_cid_weather_flag`
-- Scheduled query `bz_cid_weather_flag`, daily 14:00 UTC. Braze CDI reads it at 15:05 UTC.
-- Upstream: marketing_ops.daily_braze_weather_refresh (12:30 UTC), after the weather pull (05:00 Denver).
-- Grain: one row per customer whose flag in Braze has to CHANGE today, not one row per flagged customer.
--   weather_flag = null in the payload clears the attribute on the profile.
-- If the refresh fails there are no flags for today, so every flag clears instead of going stale.
-- Documentation: data_dictionaries/braze/custom_attribute_feeds_bz_cid.md

create or replace table `marketing-data-442316`.braze.bz_cid_weather_flag as

with cluster_weather_flag as (
select
b.store_id
, b.weather_flag
, c.cluster_id
from `marketing-data-442316`.marketing_ops.braze_weather_flag b
	join `marketing-data-442316`.marketing_ops.zip_weather_cluster c
	on c.store_zip = b.store_zip
where 1=1
and b.weather_flag is not null
and b.weather_date = current_date('America/Denver')
)

, weather_flag_order as (
select 'snow' as weather_flag, 1 as sort_order union all
select 'rain' as weather_flag, 2 as sort_order union all
select 'hot' as weather_flag, 3 as sort_order union all
select 'cold' as weather_flag, 4 as sort_order
)

-- a flag on any store covers every store in its weather cluster
, clustered_store_ids as (
select distinct
s.store_id as cluster_store_id
, f.weather_flag
from cluster_weather_flag f
	join `marketing-data-442316`.sales_ops.store_info s
	on s.weather_cluster_id = f.cluster_id
)

, todays_flag as (
select
cast(oc.mapped_cust_id as string) as external_id
, c.weather_flag
from `marketing-data-442316`.claude.order_customer oc
	join clustered_store_ids c
	on c.cluster_store_id = oc.store_id
		join weather_flag_order o
		on o.weather_flag = c.weather_flag
where 1=1
and oc.business_date > current_date('America/Denver') - 181
and oc.mapped_cust_id is not null
qualify row_number() over(partition by oc.mapped_cust_id order by o.sort_order) = 1
)

-- what Braze holds now; braze.users reloads hourly, so this is later than yesterday's sync
, held_flag as (
select
u.external_id
, json_value(u.custom_attributes.weather_flag) as weather_flag
from `marketing-data-442316`.braze.users u
where 1=1
and u.external_id is not null
and json_value(u.custom_attributes.weather_flag) is not null
)

select
current_timestamp() as UPDATED_AT
, coalesce(t.external_id, h.external_id) as external_id
, to_json(struct(t.weather_flag)) as PAYLOAD
from todays_flag t
	full outer join held_flag h
	on h.external_id = t.external_id
where coalesce(t.weather_flag, '') <> coalesce(h.weather_flag, '')
