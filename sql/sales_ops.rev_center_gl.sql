-- sales_ops.rev_center_gl
--
-- Revenue center -> GL sales account lookup, one row per revenue center name as it appears in
-- sales_ops.order_lines.rev_center_name / parent_rev_center_name. Built 2026-12-16 (steward request,
-- after wbeaman@ read the raw Brink accounting tables to reconcile FY26 catering to finance).
--
-- Source: Brink's own mapping. brink.brinkRevenueCenterAccCode.Code joins brink.AccountingCodes.Code
-- (NOT AccountingCodes.Id). Every mapped revenue center carries two codes: a 3xxx "Sales - ..." GL
-- account and a 9xxx code that is always the 3xxx code + 6000. The 9xxx descriptions in Brink
-- (e.g. Bottled Beverages -> 9055 'LABOR DOLLARS') do not describe the revenue center, so only the
-- 3xxx account is published here.
--
-- Unmapped rows are kept on purpose (gl_account_code NULL + gl_note) so a join from order_lines never
-- silently drops a line: Brink revenue centers with no GL mapping (Gift Cards, Charity, EMPL Purchases,
-- Marketing/Staff, Text to Pay, Seasonal, Warm Bowls) and the three names order_lines carries that
-- are not Brink revenue centers (Discount, Promotion, Surcharge).
--
-- Join on the exact string. Legacy (pre-2023, ALL CAPS) and current names are separate rows that map
-- to the same GL account; a lower() join would fan out.
--
-- Scheduled query 'sales_ops rev_center_gl', every day 14:20 UTC (07:20 MST / 08:20 MDT). Full rebuild,
-- under 1 MB. Exposed to standard users as claude.rev_center_gl.

create or replace table `marketing-data-442316`.sales_ops.rev_center_gl as

with rc as (
select
  r.Id as brink_rev_center_id
, any_value(r.Name) as rev_center_name
, max(r.IsOldData) as is_old_data
, logical_or(r.Active) as is_active
, count(distinct r.StoreID) as store_count
from `marketing-data-442316`.brink.brinkRevenueCenter r
group by 1
)

, gl as (
select
  m.Id as brink_rev_center_id
, a.Code as gl_account_code
, a.Description as gl_account_name
from `marketing-data-442316`.brink.brinkRevenueCenterAccCode m
	join `marketing-data-442316`.brink.AccountingCodes a
	on a.Code = m.Code
where 1=1
and a.Code between 3000 and 3999
qualify row_number() over (partition by m.Id order by a.Code) = 1
)

, synthetic as (
select * from unnest([
  struct('Discount' as rev_center_name, 'Not a Brink revenue center: order_lines discount lines. item_net_sales is 0 here; discounts are already netted into the item lines.' as gl_note)
, struct('Promotion', 'Not a Brink revenue center: order_lines promotion lines. item_net_sales is 0 here; promotions are already netted into the item lines.')
, struct('Surcharge', 'Not a Brink revenue center: order_lines surcharge lines (2018-11 to 2026-06). No GL mapping in Brink.')
])
)

select
  rc.rev_center_name
, rc.brink_rev_center_id
, if(rc.is_old_data = 1, 'legacy', 'current') as rev_center_era
, gl.gl_account_code
, gl.gl_account_name
, gl.gl_account_code is not null as is_brink_mapped
, if(gl.gl_account_code is null, 'Brink revenue center with no GL mapping in brinkRevenueCenterAccCode.', cast(null as string)) as gl_note
, rc.is_active
, rc.store_count
, current_timestamp() as built_at
from rc
	left join gl
	on gl.brink_rev_center_id = rc.brink_rev_center_id

union all

select
  s.rev_center_name
, cast(null as int64)
, 'synthetic'
, cast(null as int64)
, cast(null as string)
, false
, s.gl_note
, cast(null as bool)
, cast(null as int64)
, current_timestamp()
from synthetic s
;
