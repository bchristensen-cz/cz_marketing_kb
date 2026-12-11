---
name: braze-campaigns
description: How to query Braze marketing campaign data in BigQuery (dataset braze) — campaign/canvas activity by day and cross-channel customer engagement (email, push, SMS, RCS, banners, content cards, in-app). Use for ANY question about marketing campaigns, campaign sends, opens, clicks, engagement rates, journeys/canvases, or channel performance. Contains the canonical union templates and identity/machine-open rules so every session returns the same answer.
---

# Querying Braze Campaign Data

> **Freshness check:** read this from a clone of `https://github.com/bchristensen-cz/cz_marketing_kb` `main` pulled **this session**; an installed package, fork or saved copy may be stale, so re-clone first.

Project `marketing-data-442316`, dataset `braze`. Answers two recurring questions consistently: **which campaigns ran on which days** (cross-channel activity) and **how customers engaged and at what rate** (cross-channel engagement).

## Steps
1. **Scan the traps.** Read [`references/caveats.md`](references/caveats.md) before EVERY Braze answer (per-channel and per-table traps).
2. **Pick tables, workspace, grain and clock.** Read [`references/tables_and_identity.md`](references/tables_and_identity.md) before the first Braze query of the session: workspaces, the channel-to-table map (RCS, banners, in-app impressions), streaming-era tables, identity keys (`program_id`, `campaign_*` vs `canvas_*`, `external_user_id`) and the time columns. Full column docs: [`data_dictionaries/braze_data_dictionary.md`](../../data_dictionaries/braze_data_dictionary.md) (index + per-channel files under `data_dictionaries/braze/`; all 119 tables / 2,651 columns, Active/Empty status, refreshed 2026-09-03; `.xlsx` twin `data_dictionaries/braze_data_dictionary.xlsx`).
3. **Start from the validated unions, never rewrite them by hand.** [`sql/braze_campaign_daily_activity.sql`](../../sql/braze_campaign_daily_activity.sql) normalizes cross-channel **activity** (sends / impressions); [`sql/braze_campaign_engagements.sql`](../../sql/braze_campaign_engagements.sql) normalizes cross-channel **engagement** (opens / clicks / replies) with `is_machine_open`, `is_suspected_bot_click` and `is_human`. Both dry-run clean.
4. **"Which campaigns ran when"**: wrap the activity select as `activity_norm` and start from [`assets/campaigns_by_day.sql`](assets/campaigns_by_day.sql) (one row per campaign per day, channels active, users reached).
5. **Engagement and engagement rate**: read [`references/engagement_rules.md`](references/engagement_rules.md) first (machine opens, bot clicks, sent vs delivered denominator, attribution window), then start from [`assets/engagement_rate.sql`](assets/engagement_rate.sql). "Did customer X engage with campaign Y" = group the engagement set by `external_user_id` + `program_id`, filtered to `is_human` (Example A in the engagement template).
6. **Read the topic file the question needs:**
   - control groups, holdouts, lift, incrementality, experiment steps, `campaigns_enrollincontrol`, sync canvases: [`references/holdouts.md`](references/holdouts.md)
   - counts look low, a day looks missing, or checking stream health: [`references/currents_integrity.md`](references/currents_integrity.md)
   - pushing data to Braze (CDI) or Google Ads offline conversions: [`references/writing_out.md`](references/writing_out.md)
   - comparing channels or channel combinations on value or lift: [`references/channel_value.md`](references/channel_value.md), with [`sql/analysis/braze_channel_value_analysis.sql`](../../sql/analysis/braze_channel_value_analysis.sql) (descriptive panel, session-gating diagnostic, pooled lift by channel mix, email x text 2x2 with independence / placebo checks)
   - canvas-level reporting or automated vs manual sends: [`references/canvas_message_report.md`](references/canvas_message_report.md)
7. **Answer**, stating the workspace(s) covered, the denominator, and human-only vs all-events.

## Checklist
- [ ] Filter `workspace = 'cafe_zupas'` on every base table; catering workspace only when asked, then keep `workspace` in the grain and say which workspace(s) the answer covers.
- [ ] Filter the partition `event_date` (Denver-local date) early in every base CTE; select only the columns needed.
- [ ] Text / "SMS" questions include the `rcs_*` tables (RCS carries ~4x SMS volume).
- [ ] In-app and banner exposure = impressions (no send event); `rcs_read` is a real read, never a machine open.
- [ ] Group by `program_id` (Campaign or Canvas); true Campaigns only = `is_canvas = 0` by `campaign_id`; use `campaign_*`, never legacy `cmpgn_*`.
- [ ] `external_user_id` is the Cafe Zupas customer id; `user_id` is Braze-internal.
- [ ] `event_timestamp` is Denver wall-clock, NOT UTC: never cast it to timestamp; a UTC instant is `timestamp_seconds(<alias>.time)`.
- [ ] Headline engagement rate is `is_human` (no machine opens, no suspected bot clicks); keep the all-events rate for dashboard reconciliation.
- [ ] Default denominator is SENT (distinct sent users per `program_id`); a delivered-based rate is labelled as such.
- [ ] Order attribution: single most recent qualifying send to the same email within 24 h before `order_timestamp_utc` (48 h for Saturday sends), window applied in the join before last touch (D-026, D-033); email, push, SMS, RCS only; email identity bridge (D-021); call it "last-touch attributed" or "influenced", never "incremental"; a different window is said and not presented as the same number. Row: [`decisions/DECISIONS.md`](../../decisions/DECISIONS.md).
- [ ] Never query plumbing (`currents_raw`, `load_watermark`, `braze_stream.*`, `stg_*`, `table_rec_cnt`); `bz_cid_*` / `cdi_*` attribute feeds are out of scope here.
- [ ] No order-table filters on Braze (`storeid = 1111`, `iscatering = 0` apply to order tables only).
- [ ] All datasets are read-only; materialize only in `marketing-data-442316.scratch` (7-day expiry) with `create table`, not views over heavy unions.
- [ ] SQL follows the steward layout in [`../sales-ops-orders/references/sql_style.md`](../sales-ops-orders/references/sql_style.md) (project-only backticks, leading commas, every column aliased); never copy layout from `sql/`.
- [ ] When done: new gotcha, definition or data-quality issue? Don't edit the skill or any local copy. Create an Asana task on the **Claude Data** board (workspace cafezupas.com, project `1216769551099591`) titled `KB finding: <short title>` with what you observed, the query that surfaced it and the proposed change. The steward merges vetted findings.
