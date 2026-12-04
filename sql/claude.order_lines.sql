-- =====================================================================================
-- claude.order_lines — Claude-facing authorized view over sales_ops.order_lines.
--
-- Interface layer, per the view-first strategy (steward 2026-07-22).
--
-- Two differences from the base mart, both row filters (same 27 columns):
--   * test stores 1111 and 999 are excluded (store_id not in (1111,999)).
--   * rolling 3 years, floor 2023-01-01 as of 2026-07-30. Truncation is SILENT: an older
--     range returns zero rows, not an error, which reads to a user as "no sales". Check the
--     window before reporting an empty result.
--
-- Simplified 2026-07-30. The view previously renamed BusinessDate -> business_date and
-- left-joined store_info for store_state; the steward's full-history rebuild of
-- sales_ops.order_lines on 2026-07-30 moved BOTH upstream, so the view is select * plus
-- the two filters. See the breaking-change note in claude_skills/sales-ops-orders/SKILL.md.
--
-- Synced to the deployed view_definition 2026-12-04. The repo copy had been missing the
-- store filter, so a redeploy from it would have readmitted stores 1111 and 999.
-- =====================================================================================

create or replace view `marketing-data-442316`.claude.order_lines as
select *
from `marketing-data-442316`.sales_ops.order_lines ol
where 1=1
and ol.store_id not in (1111,999)
and ol.business_date >= date_trunc(date_sub(current_date, interval 3 year), year)
;


-- =====================================================================================
-- Post-rebuild validation. Both were verified 2026-07-30 after the full-history rebuild.
--
-- 1. Grain preserved — 1,247,320 lines for 2026-06-01 → 2026-06-07, identical to the
--    pre-rebuild count.
-- 2. store_state is NULL only for stores absent from store_info — 512 lines in that week,
--    all store 1111 / 999. Measured on the base table: the view's own store filter now
--    removes those lines, and it is load-bearing for geography on sales_ops.order_lines.
-- =====================================================================================
-- select
--   min(ol.business_date)                 as earliest
-- , max(ol.business_date)                 as latest
-- , count(*)                              as lines
-- , countif(ol.store_state is null)       as null_state
-- from `marketing-data-442316`.sales_ops.order_lines ol
-- where 1=1
-- and ol.business_date between '2026-06-01' and '2026-06-07'
-- ;
