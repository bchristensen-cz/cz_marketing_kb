-- Deployed copy of the procedure, pulled from BigQuery 2026-12-24.
-- Pipeline and schedules: data_dictionaries/braze/custom_attribute_feeds_bz_cid.md

create or replace procedure `marketing-data-442316`.marketing_ops.assign_new_zips_to_clusters()
begin
  declare epsilon_meters int64 default 64374;  -- 40 miles
  declare next_id int64;

  set next_id = (
    select coalesce(max(cluster_id), 0) from `marketing-data-442316`.marketing_ops.zip_weather_cluster
  );

  insert into `marketing-data-442316`.marketing_ops.zip_weather_cluster
    (store_zip, cluster_id, region_name, cluster_lat, cluster_lon)
  with new_zips as (
    -- zips with weather data but not yet in the cluster table
    select distinct w.store_zip, avg(w.latitude) as lat, avg(w.longitude) as lon
    from `marketing-data-442316`.marketing_ops.weather_triggers w
      join `marketing-data-442316`.sales_ops.store_info s on s.store_zip = w.store_zip
      left join `marketing-data-442316`.marketing_ops.zip_weather_cluster c on c.store_zip = w.store_zip
    where c.store_zip is null
      and s.store_id <> 1111
      and w.weather_date between date_sub(current_date(), interval 7 day) and current_date()
      and w.latitude is not null
      and w.longitude is not null
    group by w.store_zip
  )
  , cluster_centroids as (
    select cluster_id, region_name, avg(cluster_lat) as cluster_lat, avg(cluster_lon) as cluster_lon
    from `marketing-data-442316`.marketing_ops.zip_weather_cluster
    group by cluster_id, region_name
  )
  , nearest as (
    -- nearest existing cluster per new zip
    select
        n.store_zip
      , n.lat
      , n.lon
      , c.cluster_id
      , c.region_name
      , st_distance(st_geogpoint(n.lon, n.lat), st_geogpoint(c.cluster_lon, c.cluster_lat)) as dist_meters
      , row_number() over (
          partition by n.store_zip
          order by st_distance(st_geogpoint(n.lon, n.lat), st_geogpoint(c.cluster_lon, c.cluster_lat))
        ) as rn
    from new_zips n
      cross join cluster_centroids c
  )
  , assigned as (
    select
        store_zip
      , lat
      , lon
      , case when dist_meters <= epsilon_meters then cluster_id end as match_cluster_id
      , case when dist_meters <= epsilon_meters then region_name end as match_region_name
    from nearest
    where rn = 1
  )
  select
      store_zip
    , coalesce(match_cluster_id, next_id + row_number() over (
        partition by case when match_cluster_id is null then 1 else 0 end
        order by store_zip
      )) as cluster_id
    , coalesce(match_region_name, concat('Unassigned (', store_zip, ')')) as region_name
    , lat as cluster_lat
    , lon as cluster_lon
  from assigned;
end;
