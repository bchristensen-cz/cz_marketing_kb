# Tables, workspaces, identity keys and time columns

> Part of the `braze-campaigns` skill. Read `../SKILL.md` first; this file is loaded on demand. **Read it when:** before the first Braze query of the session, and whenever you pick tables, a workspace, an identity grain or a time column.
> Moved verbatim from `SKILL.md` on 2026-12-11 (steps + checklist restructure).

## Workspaces (added with the 2026-07 streaming switch)

Every event table now carries a **`workspace`** column with two values:

- `cafe_zupas` — main workspace (~99% of volume)
- `cafe_zupas_catering` — separate catering workspace

**Canonical default: filter `workspace = 'cafe_zupas'`** on every base table. Include the catering workspace only when explicitly asked — and when you do, keep `workspace` in the grain, because campaign ids never cross workspaces. Always state which workspace(s) an answer covers when catering is in scope.

## The core idea: one campaign spans many channels and many tables

A single campaign can reach a customer through **email, push notification, SMS, RCS, an in-app message, an on-site/in-app Banner, or a Content Card**. Braze writes each channel's events to **separate tables**, and each event type (send, delivery, open, click, bounce, …) is also its own table. To reason about a campaign as a whole you must **union the relevant per-channel tables together** into one normalized shape, then aggregate.

Channel → table mapping used by the templates:

| Channel | Activity / exposure (campaign "running") | Engagement (opens/clicks/replies) |
|---|---|---|
| Email | `email_send` | `email_open`, `email_click` |
| Push | `pushnotification_send` | `pushnotification_open` |
| SMS | `sms_send` | `sms_shortlinkclick` (click), `sms_inboundreceive` (reply) |
| RCS † | `rcs_send` | `rcs_read` (≈open), `rcs_click`, `rcs_inboundreceive` (reply) |
| Content Card | `contentcard_send` | `contentcard_click` |
| Banner † | `banner_impression` * | `banner_click` |
| In-app message | `inappmessage_impression` * | `inappmessage_click` |

\* In-app messages and Banners have **no send event** in Braze Currents. The closest "the campaign was shown" signal is the **impression**, so the activity template tags these `activity_type = 'impression'` while everything else is `'send'`.

† Added with the 2026-07 streaming switch. **RCS now carries most text-message volume** (~4x SMS) — any "SMS/text campaign" question must include the `rcs_*` tables or it will badly undercount. `rcs_read` is a genuine device read receipt (treated as an open, never a machine open).

Other tables exist per channel (delivery, bounce, abort, unsubscribe, mark-as-spam, soft bounce, etc.) — see `data_dictionaries/braze_data_dictionary.md` (index + per-channel files under `data_dictionaries/braze/`). They aren't part of these two templates but follow the same column conventions, so you can add them the same way (e.g., swap `email_send` for `email_delivery` to switch the denominator to delivered).

### Streaming-era tables (added 2026-07)

The switch to streaming ingestion (Currents → `braze_stream` → merged into `braze`) added 50 tables (119 total). Status as of 2026-09-03 (row counts from `__TABLES__`):

- **Active, in the templates**: `banner_impression` (135k), `banner_click` (5k), `rcs_send` (50k), `rcs_delivery` (44k), `rcs_read` (10k), `rcs_click` (6k), `rcs_inboundreceive` (2k).
- **Active, not in the templates** (operational / diagnostic): `rcs_rejection` (6k, `is_sms_fallback` marks RCS→SMS fallback), `rcs_abort`, `email_deferral` (806k), `inappmessage_abort`, `canvas_exit_matchedaudience`, `canvasstep_progression` (287M — granular journey flow), `pushnotification_tokenstatechange` (265k), `webhook_failure` (3.6M), `location` (524k).
- **Present but empty** (channels not in use): `line_*` (LINE), `whatsapp_*` (WhatsApp), `liveactivity_*`, `agentconsole_*`, `featureflag_impression`, `installattribution`, `sms_carriersend`, `pushnotification_iosforeground`, all `*_retry` (incl. `email_retry`), `banner_abort`/`banner_dismiss`, `contentcard_abort`/`contentcard_dismiss`. If these light up, extend the templates the same way.
- **Original-era tables changed too**: 42 of the 69 gained columns — `workspace` everywhere; `is_suspected_bot_click` + `suspected_bot_click_reason` on `email_click` / `sms_shortlinkclick` (and `rcs_click`); `is_sms_fallback` on `sms_delivery` / `sms_deliveryfailure` / `sms_rejection`; `push_token` on push send/bounce.
- **Plumbing — never query for analysis**: `currents_raw`, `load_watermark`, the whole `braze_stream` dataset, `stg_*`, `table_rec_cnt`.
- **Custom attribute feeds** (`bz_cid_*`, `cdi_*`, `users`, `global_holdout`, points/user-id sync tables): Cafe Zupas profile/attribute syncs, not campaign events — out of scope for this skill.

## Identity keys you must understand

Every event row carries both a Campaign identity and a Canvas identity, plus message/variation and dispatch keys. Pick the right grain for the question.

- **`campaign_id` / `campaign_name`** — a Braze *Campaign*. Populated when the message came from a campaign.
- **`canvas_id` / `canvas_name`** — a Braze *Canvas* (a multi-step, often multi-channel journey). Populated when the message came from a Canvas. When a Canvas sends, `campaign_*` is typically empty and `canvas_*` is set.
- **`is_canvas`** — `1` if the message originated from a Canvas, else `0`. Use it to label the source. **Streaming-era tables (`banner_*`, `rcs_*`) don't have this column** — derive it: `case when coalesce(canvas_id, '') <> '' then 1 else 0 end` (the templates already do).
- **`program_id` / `program_name`** (derived, not a real column) — the templates coalesce the two into a single identity so a "campaign" delivered as a Campaign *or* a Canvas lines up:

  ```sql
  case when is_canvas = 1 then 'canvas' else 'campaign' end as program_type
  , coalesce(nullif(campaign_id, ''), canvas_id) as program_id
  , coalesce(nullif(campaign_name, ''), canvas_name) as program_name
  ```

  Group by `program_id` for the broad "campaign or journey" view. If you only want true Campaigns, filter `is_canvas = 0` and group by `campaign_id`.

- **`canvas_step_id` / `canvas_step_name`** — which step of a Canvas produced the event (a Canvas's email step vs SMS step).
- **`message_variation_id` / `message_variation_name`** — the A/B variant.
- **`send_id`** — groups all messages from one send; useful for send-level analytics. Note `sms_shortlinkclick`, `sms_inboundreceive`, `rcs_read`, and the `banner_*` tables have **no `send_id`** (the templates null it); `banner_*` tables also lack `dispatch_id`.
- **`dispatch_id`** — one dispatch batch to a user; usable to tie an engagement back to a specific send.
- **`external_user_id`** — the **Cafe Zupas customer ID**. This is the join key to customers and to other datasets (e.g., `sales_ops`). `user_id` is Braze's internal `braze_id`.

> **`campaign_*` vs `cmpgn_*`:** the export includes both naming styles for the same attributes; `cmpgn_*` is a legacy duplicate. Use `campaign_*`.

## Time columns

- **`event_date`** (DATE, **America/Denver local date**) — the **partition column**. Always filter it (`where event_date between @start_date and @end_date`) in every base table for cost control. This is the date to group by for "by day". It is the Denver-local calendar day of the event, not the UTC date (measured 2026-09-03: `event_date = date(event_timestamp)` on 100% of `email_send` rows every day sampled; the UTC date `date(timestamp_seconds(time))` only matches ~97–99% — the late-evening rows roll to the next UTC day).
- **`event_timestamp`** (DATETIME, **America/Denver wall-clock, follows US Mountain DST**) — precise event time in Mountain time. **It is NOT UTC**, despite earlier revisions of this file saying so. `extract(hour from event_timestamp)` is already a Mountain-time hour. Never wrap it in `cast(... as timestamp)`, `timestamp(...)`, or `datetime(cast(... as timestamp), 'America/Denver')` — all three assert UTC on a local value and land 6–7 hours early.
- **`time`** (INT64, Unix epoch seconds, **true UTC**) — the only unambiguous UTC clock on the event tables. **For a UTC instant use `timestamp_seconds(<alias>.time)`.** This is the Braze side of every cross-source comparison to `order_timestamp_utc`.
- **`local_event_datetime`** — event time in the *user's* zone (`timezone` column; differs from `event_timestamp` for out-of-Mountain users); not present on every table. Use for user-local daypart only.

> **🚨 Verified 2026-09-03 — `event_timestamp` is Denver local, not UTC (Asana 1217708981759181, 1218166682517918).** Measured against `timestamp_seconds(time)` on `email_send`: the gap is exactly **−7 h on a January day** and **−6 h on every summer day** sampled March → September, 100% of rows, both workspaces, pre-streaming history included — zero variance, so it is a clock definition, not drift, and the DST step confirms the zone. An earlier 2026-08-20 pass found the same 360-minute offset on 16.8M events across 8 tables (`canvas_entry`, `email_send`, `email_open`, `pushnotification_send`, `inappmessage_impression`, `inappmessage_click`, `campaigns_enrollincontrol`, `rcs_send`). Verification query (leading commas, lowercase, partition-bounded):
>
> ```sql
> select
> es.event_date
> , es.workspace
> , datetime_diff(es.event_timestamp, datetime(timestamp_seconds(es.time)), hour) as ts_minus_utc_hours
> , countif(es.event_date = date(es.event_timestamp)) / count(*) as pct_event_date_is_local_date
> , countif(es.event_date = date(timestamp_seconds(es.time))) / count(*) as pct_event_date_is_utc_date
> , count(distinct es.id) as sends
> from `marketing-data-442316`.braze.email_send es
> where 1=1
> and es.event_date in (date '2026-01-15', date '2026-03-05', date '2026-03-10', date '2026-06-15', date '2026-09-03')
> group by es.event_date, es.workspace, ts_minus_utc_hours
> order by es.event_date, es.workspace
> ```
>
> Expected: `ts_minus_utc_hours` = −7 before 2026-03-08 and −6 after; `pct_event_date_is_local_date` = 1.0; `pct_event_date_is_utc_date` < 1.0.
>
> **Practical damage.** A session that followed the previous revision converted an already-local value with `datetime(cast(event_timestamp as timestamp), 'America/Denver')` and looked 6 hours early — a 4:42pm broadcast appeared not to have loaded ("data stops at 4:02pm") when the whole 4–6pm send was present. Any hour-of-day / daypart cut built on the old guidance is off by 6–7 h, and any Braze↔orders window built on `cast(event_timestamp as timestamp)` vs `order_timestamp_utc` puts the exposure 6–7 h *before* it happened — an "order after exposure" test silently sweeps in orders that preceded the message, and a 72-hour window is really −6 h → +66 h. This is the same asserts-UTC-on-a-local-value anti-pattern `references/caveats.md` documents on the order side for `timestamp(order_datetime)`, now on the Braze side — and because both errors push their clock *earlier* by a similar amount, they partially cancel on Mountain-time stores, which is likely why neither surfaced for a month.

## The activity template (was Pattern 1)

It unions the seven activity tables (email, push, SMS, RCS, content card, banner, in-app) into a CTE `activity`, then exposes a normalized row per event with `workspace` / `program_id` / `program_name` / `channel` / `activity_type`. Build the "by day" answer on top:

This gives one row per campaign per day, with the channels it ran on and how many customers it reached — the historical "what was live when" view that later analysis builds on. Drop `event_date` from the grain for a per-campaign lifetime summary, or add `channel` to the grain for a day × campaign × channel matrix.

The rollup itself is `assets/campaigns_by_day.sql`.
