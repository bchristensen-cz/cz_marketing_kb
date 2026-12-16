-- claude.rev_center_gl
-- Authorized view exposing sales_ops.rev_center_gl to standard users: revenue center name -> GL sales
-- account (3xxx) from Brink's own mapping. Build: sql/sales_ops.rev_center_gl.sql (daily scheduled CTAS).
--
-- Straight pass-through, no PII. The claude dataset is authorized on sales_ops at the dataset level, so no grant.
-- Deployed 2026-12-16.

create or replace view `marketing-data-442316`.claude.rev_center_gl as
select
  *
from `marketing-data-442316`.sales_ops.rev_center_gl g
;
