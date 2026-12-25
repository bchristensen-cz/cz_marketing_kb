-- Deployed copy of the procedure, pulled from BigQuery 2026-12-24.
-- Pipeline and schedules: data_dictionaries/braze/custom_attribute_feeds_bz_cid.md

create or replace procedure `marketing-data-442316`.marketing_ops.daily_braze_weather_refresh()
begin
  declare last_pull timestamp;
  declare today_forecast_cnt int64;

  -- step 0: staleness assertion
  -- abort if the daily_weather job hasn't populated fresh data within the last 2 hours.
  -- this prevents pushing yesterday's flags to braze when the upstream job has silently failed.
  set last_pull = (
    select max(pulled_at_utc) from `marketing-data-442316`.marketing_ops.weather_triggers
  );
  set today_forecast_cnt = (
    select count(*) from `marketing-data-442316`.marketing_ops.weather_triggers
    where record_type = 'forecast'
      and weather_date = current_date()
      and source = 'weatherapi'
  );

  if last_pull is null or last_pull < timestamp_sub(current_timestamp(), interval 2 hour) then
    raise using message = format(
        'weather_triggers is stale; max(pulled_at_utc)=%t. aborting braze refresh to avoid pushing stale flags.',
        last_pull
    );
  end if;
  if today_forecast_cnt = 0 then
    raise using message = format(
        'no weatherapi forecasts for %t in weather_triggers; aborting braze refresh.',
        current_date()
    );
  end if;

  -- step 1: log coverage gaps (informational - shows in query history)
  -- any store with fewer than 28 days of recent actuals is missing baseline data
  select
      'coverage_gap' as alert_type
    , s.store_id
    , s.store_zip
    , coalesce(w.days_of_history, 0) as days_of_history
  from `marketing-data-442316`.sales_ops.store_info s
    left join (
      select store_zip, count(distinct weather_date) as days_of_history
      from `marketing-data-442316`.marketing_ops.weather_triggers
      where record_type = 'actual'
        and weather_date between date_sub(current_date(), interval 28 day) and date_sub(current_date(), interval 1 day)
      group by store_zip
    ) w on w.store_zip = s.store_zip
  where s.store_id <> 1111
    and (w.days_of_history is null or w.days_of_history < 28)
  order by days_of_history;

  -- step 2: rebuild braze_weather_flag
  create or replace table `marketing-data-442316`.marketing_ops.braze_weather_flag as
  with baseline as (
    select
        store_zip
      , avg(temp_max_f) as avg_temp_max_f
      , stddev(temp_max_f) as stddev_temp_max_f
      , avg(temp_min_f) as avg_temp_min_f
      , stddev(temp_min_f) as stddev_temp_min_f
    from `marketing-data-442316`.marketing_ops.weather_triggers
    where record_type = 'actual'
      and weather_date between date_sub(current_date(), interval 28 day) and date_sub(current_date(), interval 1 day)
    group by store_zip
  )
  , today_forecast as (
    select
        w.store_zip
      , w.weather_date
      , w.temp_max_f
      , w.temp_min_f
      , w.precip_in
      , w.snow_in
      , w.weather_code
      , l.category as weather_category
      , l.severity as weather_severity
    from `marketing-data-442316`.marketing_ops.weather_triggers w
      left join `marketing-data-442316`.marketing_ops.weatherapi_code_lookup l
        on l.weather_code = w.weather_code
    where w.record_type = 'forecast'
      and w.weather_date = current_date()
      and w.source = 'weatherapi'
  )
  , flagged as (
    select
        f.store_zip
      , f.weather_date
      , f.temp_max_f
      , f.temp_min_f
      , f.precip_in
      , f.snow_in
      , f.weather_code
      , f.weather_category
      , f.weather_severity
      , b.avg_temp_max_f
      , b.stddev_temp_max_f
      , b.avg_temp_min_f
      , b.stddev_temp_min_f
      , case
          when f.snow_in >= 1.0
            or (f.weather_category in ('Snow','Ice') and f.weather_severity in ('moderate','severe'))
          then 'snow'
          when f.precip_in >= 0.25
            or (f.weather_category in ('Rain','Drizzle','Sleet','Thunder') and f.weather_severity in ('moderate','severe'))
          then 'rain'
          when f.temp_max_f > b.avg_temp_max_f + 2 * b.stddev_temp_max_f and f.temp_max_f >= 80 then 'hot'
          when f.temp_min_f < b.avg_temp_min_f - 2 * b.stddev_temp_min_f and f.temp_min_f <= 45 then 'cold'
          else null
        end as weather_flag
    from today_forecast f
      left join baseline b on b.store_zip = f.store_zip
  )
  select
      s.store_id
    , s.store_name
    , f.store_zip
    , f.weather_date
    , f.weather_flag
    , round(f.temp_max_f, 1) as forecast_temp_max_f
    , round(f.temp_min_f, 1) as forecast_temp_min_f
    , round(f.precip_in, 2) as forecast_precip_in
    , round(f.snow_in, 1) as forecast_snow_in
    , f.weather_code
    , f.weather_category
    , f.weather_severity
    , round(f.avg_temp_max_f, 1) as baseline_avg_temp_max_f
    , round(f.stddev_temp_max_f, 2) as baseline_stddev_temp_max_f
    , round(f.avg_temp_min_f, 1) as baseline_avg_temp_min_f
    , round(f.stddev_temp_min_f, 2) as baseline_stddev_temp_min_f
  from flagged f
    join `marketing-data-442316`.sales_ops.store_info s on s.store_zip = f.store_zip
  where s.store_id <> 1111;

  -- step 3: merge today's flags into history (idempotent)
  merge `marketing-data-442316`.marketing_ops.braze_weather_flag_history h
  using `marketing-data-442316`.marketing_ops.braze_weather_flag f
    on h.store_id = f.store_id and h.weather_date = f.weather_date
  when matched then update set
      store_name                 = f.store_name
    , store_zip                  = f.store_zip
    , weather_flag               = f.weather_flag
    , forecast_temp_max_f        = f.forecast_temp_max_f
    , forecast_temp_min_f        = f.forecast_temp_min_f
    , forecast_precip_in         = f.forecast_precip_in
    , forecast_snow_in           = f.forecast_snow_in
    , weather_code               = f.weather_code
    , weather_category           = f.weather_category
    , weather_severity           = f.weather_severity
    , baseline_avg_temp_max_f    = f.baseline_avg_temp_max_f
    , baseline_stddev_temp_max_f = f.baseline_stddev_temp_max_f
    , baseline_avg_temp_min_f    = f.baseline_avg_temp_min_f
    , baseline_stddev_temp_min_f = f.baseline_stddev_temp_min_f
    , snapshot_ts                = current_timestamp()
  when not matched then insert (
      store_id, store_name, store_zip, weather_date, weather_flag
    , forecast_temp_max_f, forecast_temp_min_f, forecast_precip_in, forecast_snow_in
    , weather_code, weather_category, weather_severity
    , baseline_avg_temp_max_f, baseline_stddev_temp_max_f
    , baseline_avg_temp_min_f, baseline_stddev_temp_min_f
    , snapshot_ts
  ) values (
      f.store_id, f.store_name, f.store_zip, f.weather_date, f.weather_flag
    , f.forecast_temp_max_f, f.forecast_temp_min_f, f.forecast_precip_in, f.forecast_snow_in
    , f.weather_code, f.weather_category, f.weather_severity
    , f.baseline_avg_temp_max_f, f.baseline_stddev_temp_max_f
    , f.baseline_avg_temp_min_f, f.baseline_stddev_temp_min_f
    , current_timestamp()
  );

  -- step 4: assign any new zips into the cluster table (stable assignment)
  call `marketing-data-442316`.marketing_ops.assign_new_zips_to_clusters();

  -- step 5: sync weather_cluster_id onto store_info for any new or changed stores
  update `marketing-data-442316`.sales_ops.store_info s
  set s.weather_cluster_id = z.cluster_id
  from `marketing-data-442316`.marketing_ops.zip_weather_cluster z
  where s.store_zip = z.store_zip
    and (s.weather_cluster_id is null or s.weather_cluster_id <> z.cluster_id);
end;
