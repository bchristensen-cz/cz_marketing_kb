# Join patterns: loyalty to orders, balance to expiring

> Part of the `sessionm-loyalty` skill. **Read this before joining any loyalty object to order data or to another loyalty object.** Templates: assets `member_orders_by_program.sql` and `balance_with_expiring_90d.sql`.

**Loyalty → order data.** The join key is `sm_external_user_id`, which every loyalty view carries and which matches `claude.order_customer.sm_external_user_id` (verified 100%, 211,541 of 211,541 distinct ids in a two-month window). `sm_external_user_id` and `order_customer.mapped_cust_id` are the same id space, so signup-cohort questions join `sm_external_user_id` to `mapped_cust_id`.

Aggregate orders to one row per member **before** joining any loyalty object. Joining orders straight to `loyalty_points_balance` repeats the balance once per order and repeats `net_sales` for members with two point-account rows (fixed here 2026-12-04).

> `external_user_mappings` also holds `amperity` ids, but Cafe Zupas uses **only** the `cafezupas` type (steward, 2026-07-28). The views expose only that one; don't reintroduce amperity.

**Balance → expiring** joins on the same grain: member + account (`user_id` and `point_account_name`).
