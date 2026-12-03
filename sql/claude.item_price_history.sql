-- claude.item_price_history
-- Authorized view exposing sales_ops.item_price_history to standard users.
--
-- Why it exists: brinkItems only carries today's price (and lags it: Fountain Bev rings $3.19 chain-wide
-- since 2026-01-19 while the master says $2.99), so "what did X cost on date Y" and "when did the price
-- change" had no answer for a standard user. sales_ops.item_price_history rebuilds price history from the
-- price rung on every sale line; this view exposes it.
--
-- The claude dataset is authorized on sales_ops at the DATASET level (targetTypes: VIEWS), so this view
-- inherits access with no extra grant.
--
-- Straight pass-through: no PII, no partition column, 271,335 rows (2026-12-03). Nothing dropped, renamed
-- or filtered; the sales_ops.item_price_history dictionary applies verbatim. Use is_active (not is_current)
-- for today's price list.
--
-- Deployed 2026-12-03.

create or replace view `marketing-data-442316`.claude.item_price_history as
select
  *
from `marketing-data-442316`.sales_ops.item_price_history h
;
