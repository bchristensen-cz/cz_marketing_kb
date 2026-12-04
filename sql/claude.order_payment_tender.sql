-- claude.order_payment_tender: thin wrapper over the sales_ops.order_payment_tender table.
-- The build lives in sql/sales_ops.order_payment_tender.sql (daily scheduled CTAS).
-- Synced to the deployed view_definition 2026-12-03.
create or replace view `marketing-data-442316`.claude.order_payment_tender as
select *
from `marketing-data-442316`.sales_ops.order_payment_tender p
where 1=1
and p.business_date >= date_trunc(date_sub(current_date, interval 3 year), year)
