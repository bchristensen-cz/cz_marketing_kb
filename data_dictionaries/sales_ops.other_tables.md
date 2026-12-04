# Data Dictionary: other `sales_ops` tables (steward reference)

**None of these tables is approved for standard-user analysis. Steward reference only.** They are
live in `marketing-data-442316.sales_ops` but have no dictionary of their own. This file records
what each one is, who maintains it and what is wrong with it, so nobody has to rediscover it.
All facts measured 2026-12-04 unless dated otherwise. Schedules are pinned to UTC, so the
Mountain time moves an hour at each DST change.

Documented elsewhere, not here:

- `sales_ops.order_line_discount_detail`: in [`claude.order_line_discount_detail.md`](claude.order_line_discount_detail.md).
- `sales_ops.order_payment_tender`: in [`claude.order_payment_tender.md`](claude.order_payment_tender.md).
- `sales_ops.date_dim`: in [`claude.date_dim.md`](claude.date_dim.md).

## `cs_comp_points`

- **Status:** live, rebuilt daily (`create or replace`) at 13:15 UTC (06:15 MST / 07:15 MDT). No repo SQL.
- **Grain:** (`external_user_id`, `create_date`), unique. 8,530 rows.
- **Columns:** `external_user_id` INT64, `create_date` DATE, `points_comped` FLOAT64,
  `comped_count` INT64, `order_cnt` INT64, `netsales` FLOAT64.
- **Logic:** customer-service point comps from `sessionM.user_point_transactions` since 2025-09-01
  where `reference_type = 'CZ Support Team'`, joined to orders and net sales in the 30 days after
  the comp through `order_customer` + `order_sequence` on `mapped_cust_id`.
- **Warning:** it classifies on `reference_type`, which the `sessionm-loyalty` skill says never to
  treat as an enum.

## `rfm`

- **Status:** live, rebuilt daily (`create or replace`) at 14:45 UTC (07:45 MST / 08:45 MDT). No repo SQL.
- **Grain:** one row per `mapped_cust_id`. 686,720 rows.
- **Columns:** `mapped_cust_id` INT64, `days_since_last_order` INT64, `order_cnt` INT64,
  `netsales` FLOAT64, `r_score` / `f_score` / `m_score` / `fm_score` INT64, `recency_band` STRING,
  `fm_band` STRING, `rfm_weighted` FLOAT64, `rfm_segment` STRING.
- **Logic:** trailing 365 days of `claude.order_customer`, non-catering, internal email domains
  excluded, `ntile(5)` scores weighted R 50% / F 30% / M 20%, 15 named segments.
- **Warnings:** recency comes from `customer_attribute` columns through the view, so it inherits
  the `customer_attribute` staleness (in MST that build runs before the 05:02 MT order marts
  rebuild and is a day behind its own `attribute_asof_date`; see
  [`sales_ops.customer_attribute.md`](sales_ops.customer_attribute.md)). It also uses UTC
  `current_date()`.

## `cust_info`

- **Status:** unmaintained. Last written 2026-09-15 08:55 MT; no build has run since.
- **Grain:** one row per `mapped_cust_id`. 1,264,717 rows.
- **Columns:** `mapped_cust_id` INT64, `FirstName` STRING, `LastName` STRING, `Phone` INT64,
  `EncodedCzId` STRING, `dob` DATE, `gender` STRING, `first_order_datetime` TIMESTAMP,
  `last_order_datetime` TIMESTAMP, `lifetime_order_count` INT64.
- **Warnings:** holds names and phone numbers (PII) in `sales_ops`. It is still read every day by
  the `shared_datasets.google_offline_conversions` build (the Google Ads offline conversions
  upload) and by the 14:45 UTC script headed `create and modify the menu_item_meta_data table`, so both run on a frozen September copy.

## `order_email_acct_assoc`

- **Status:** static one-off, created and last written 2026-08-28. No job maintains or reads it.
- **Grain:** one row per `order_email` (85,321 rows, one duplicate email).
- **Columns:** `order_email` STRING, `mapped_cust_id` INT64, `start_timestamp` TIMESTAMP,
  `start_date` DATE, `end_timestamp` TIMESTAMP, `end_date` DATE, `created_acct` BOOL,
  `create_timestamp` TIMESTAMP, `updated_timestamp` TIMESTAMP.
- **Warning:** looks like an abandoned prototype of the guest email mapping (`end_date` NULL and
  `created_acct` false on every row). Candidate to drop. `sales_ops.cust_map` is the live map.

## `menu_item_meta_data`

- **Status:** hand-loaded on 2025-12-04 and never written since. 96 rows.
- **Grain:** (`rev_center_name`, `item_grp_name`); `item_grp_name` alone is also unique.
- **Columns:** `rev_center_name` STRING, `item_grp_name` STRING, then INT64 0/1 flags
  `high_protein`, `sweet`, `vto`, `tex_mex`, `low_cal`, `vegetarian`, `warm_sandwich`,
  `cold_sandwich`, `low_carb`, `savory`, `spicy`, `gluten_free`.
- **Warnings:** the daily 14:45 UTC (07:45 MST) script named after it only **reads** it, joining on
  item name to set the Braze l90 menu-choice attributes. 19 entree names selling today have no row,
  carrying 16.6% of trailing-28-day entree units, so every item launched in 2026 is unflagged; 42
  of the 96 rows match nothing selling now (55 match no selling entree). Its `vto` flag is a frozen December 2025 list and is
  unrelated to `sales_ops.vto_items`.

## `vto_items`

- **Status:** live, rebuilt every Monday 13:00 UTC (06:00 MST / 07:00 MDT), 30 minutes before the
  13:30 UTC `item_daily` / `items` build, so it reads the previous day's build. 11 rows on 2026-11-30.
- **Grain:** one row per `item_id`.
- **Columns:** `launch_date` DATE, `item_id` INT64, `item_name` STRING, `item_size` STRING,
  `item_grp_name` STRING, `rev_center_name` STRING.
- **Deployed definition (since 2026-10-29):** from `sales_ops.item_daily` days with
  `lines_as_item > 0`, an item is in when its first day above 25 lines falls in the last 91 days and
  it has had a day above 100 total lines (`launch_date` = that day). Any revenue centre, catering
  included, so it is not limited to entrees. It holds current launches only.
- **Warning:** [`sql/sales_ops.vto_items.sql`](../sql/sales_ops.vto_items.sql) is a later revision
  that was never deployed (no `lines_as_item` filter, excludes the `Modifiers` revenue centre). It
  would add five items to the live list. Steward decision pending. Downstream: `braze.is_vto_cust`.

## `google_reviews`

- **Status:** live, daily `delete` + `insert` from `staging.google_reviews` at 15:10 UTC
  (08:10 MST / 09:10 MDT). No repo SQL.
- **Grain:** one row per `reviewId`. 98,758 rows, 2010-09-04 forward, Google only.
- **Warning:** not approved. `claude.online_reviews` (Tattle) is the approved review source; this
  table has a different source and a longer history, so the two will not tie.

## `etl_rerun_orders_20260717`

- **Status:** dead one-off. 5,229 rows, created 2026-07-17 for that day's ETL rerun, untouched and
  unreferenced since. Candidate to drop.
