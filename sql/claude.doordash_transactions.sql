-- claude.doordash_transactions
-- Authorized view exposing sales_ops.doordash_transactions to standard users: DoorDash merchant transaction
-- detail (order subtotal, commission, marketing / ad fees, error charges, adjustments, net payout) mapped to
-- Brink store ids and, from 2024-09, to the Brink order. Build: sql/sales_ops.doordash_transactions.sql.
--
-- Straight pass-through, no customer PII (DoorDash sends no guest fields). The claude dataset is authorized on
-- sales_ops at the dataset level, so no grant. Partitioned on transaction_date: filter it.
-- Deployed 2026-12-16.

create or replace view `marketing-data-442316`.claude.doordash_transactions as
select
  *
from `marketing-data-442316`.sales_ops.doordash_transactions d
;
