-- claude.try2_component_price
-- Authorized view exposing sales_ops.try2_component_price to standard users.
--
-- Why it exists (steward request 2026-12-08): a soup / sandwich / salad / bowl is worth less inside a Try 2 Combo
-- than sold alone, and Brink rings components at $0, so claude.item_price_history cannot show it. This is the
-- allocated in-combo value per week x item x price channel, chain-wide, beside the standalone price. It is a
-- distribution (depends on the partner item), not a rung price.
--
-- Straight pass-through, no PII. The claude dataset is authorized on sales_ops at the dataset level, so no grant.
-- Deployed 2026-12-08.

create or replace view `marketing-data-442316`.claude.try2_component_price as
select
  *
from `marketing-data-442316`.sales_ops.try2_component_price t
;
