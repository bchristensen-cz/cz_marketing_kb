-- braze users/track load (no cdi sync), CATERING workspace: sf_type / sf_industry = Salesforce Account.Type / Account.Industry
-- one row per cafe_zupas_catering profile that matches a Salesforce contact whose account has either field filled
-- ponytail: one-time build, salesforce_raw is a single snapshot (2026-12-14). schedule this only once that load recurs,
-- and switch to a merge that moves updated_at on change only, or every run resends every profile

create or replace table `marketing-data-442316`.braze.cdi_sf_account_attributes as
with sends as (
-- known catering profiles, so the sync does not create new ones
select es.external_user_id as external_id
, array_agg(lower(trim(es.email_address)) order by es.time desc limit 1)[offset(0)] as email
from `marketing-data-442316`.braze.email_send es
where es.event_date >= '2024-12-16'
and es.workspace = 'cafe_zupas_catering'
and nullif(es.external_user_id, '') is not null
group by 1
)
, points as (
select p.external_id
, max(lower(json_value(p.payload.sessionM_userid))) as sm_user_id
from `marketing-data-442316`.braze.cat_points_update p
group by 1
)
, sm_users as (
select lower(u.user_id) as sm_user_id
, max(regexp_replace(lower(trim(u.email)), r'^cater_', '')) as email
from `marketing-data-442316`.sessionM.users u
group by 1
)
, profiles as (
select external_id
, coalesce(s.email, u.email) as email
, p.sm_user_id
from sends s
	full join points p
	using (external_id)
	left join sm_users u
	on u.sm_user_id = p.sm_user_id
)
, contacts as (
select c.Id as contact_id
, c.LastModifiedDate as modified_at
-- stored as text floats: 1234567.0, 1.2345678E7
, cast(safe_cast(safe_cast(nullif(c.Customer_Id__c, '') as float64) as int64) as string) as customer_id
, lower(nullif(c.Loyalty_User_Id__c, '')) as sm_user_id
, lower(trim(nullif(c.Email, ''))) as email
-- 113 accounts hold a record type id in Type
, case when a.Type like '0125%' then null else nullif(trim(a.Type), '') end as sf_type
, nullif(trim(a.Industry), '') as sf_industry
from `marketing-data-442316`.salesforce_raw.Contact c
	join `marketing-data-442316`.salesforce_raw.Account a
	on a.Id = c.AccountId
where lower(c.IsDeleted) = 'false'
and lower(a.IsDeleted) = 'false'
)
, matches as (
select p.external_id, 1 as match_rank, c.* from profiles p join contacts c on c.customer_id = p.external_id
union all
select p.external_id, 2 as match_rank, c.* from profiles p join contacts c on c.sm_user_id = p.sm_user_id
union all
select p.external_id, 3 as match_rank, c.* from profiles p join contacts c on c.email = p.email
)
select
  current_timestamp() as UPDATED_AT
, m.external_id
, json_strip_nulls(to_json(struct(m.sf_type, m.sf_industry))) as PAYLOAD
, case m.match_rank when 1 then 'customer_id' when 2 then 'loyalty_id' else 'email' end as matched_on
from matches m
where m.sf_type is not null or m.sf_industry is not null
qualify row_number() over (partition by m.external_id order by m.match_rank, m.modified_at desc, m.contact_id) = 1;
