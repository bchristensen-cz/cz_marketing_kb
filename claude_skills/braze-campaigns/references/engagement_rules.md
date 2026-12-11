# Engagement rules: human vs machine, denominator, attribution

> Part of the `braze-campaigns` skill. Read `../SKILL.md` first; this file is loaded on demand. **Read it when:** any engagement, open, click or engagement-rate question, and any question that credits orders to a send.
> Moved verbatim from `SKILL.md` on 2026-12-11 (steps + checklist restructure). The query template is `assets/engagement_rate.sql`; the full engagement union is `sql/braze_campaign_engagements.sql`.

## Customer engagement and engagement rate (was Pattern 2)

Full template: **`sql/braze_campaign_engagements.sql`**.

It unions the engagement tables into a CTE `engagements`, normalized to one row per open/click/reply with `program_id`, `channel`, `engagement_type`, the two non-human flags `is_machine_open` and `is_suspected_bot_click`, and their combination **`is_human`** (`not is_machine_open and not is_suspected_bot_click`).

**Did a customer engage with a campaign?** Group the normalized set by `external_user_id` + `program_id` (filter `is_human` for true human engagement). See *Example A* in the template.

**Engagement rate (default denominator = SENT):** the template's *Example B* builds a `sent` base from the send/impression tables and an `engaged` base from the engagement union, then divides distinct engaged users by distinct sent users per `program_id`:

```text
engagement_rate = distinct engaged users / distinct sent users   (per program_id)
```

It reports two variants side by side:

- **`engagement_rate_human`** — `is_human` only: excludes machine opens and suspected bot clicks. Use this as the headline rate.
- **`engagement_rate_all`** — every open/click including machine opens and bot clicks.

Add `channel` to both the `sent` and `engaged` grains for a per-channel engagement-rate breakdown of the same campaign.

### Machine opens (Apple Mail Privacy Protection)

Email `email_open` rows include proxy/"machine" opens (notably Apple MPP) that fire automatically and are **not** human actions. Only `email_open` can be a machine open; the template computes:

```sql
coalesce(lower(machine_open) = 'true', false) as is_machine_open
```

and sets `is_machine_open = false` on all non-email engagements. Default to the human-only metric; keep the all-opens metric available for reconciliation against Braze's dashboard, which counts all opens.

### Bot clicks (added 2026-09-03)

Braze now flags suspected bot / security-scanner clicks with **`is_suspected_bot_click`** (plus a `suspected_bot_click_reason`) on `email_click`, `sms_shortlinkclick`, and `rcs_click`. The template carries it through as `coalesce(is_suspected_bot_click, false)` on those three tables and `false` elsewhere, then folds it with machine opens into `is_human`. Treat bot clicks like machine opens: excluded from the headline rate, retained in the all-events metric.

### Why "sent" as the denominator (and how to switch to delivered)

We default to **sent** because it's consistent across every channel (in-app/banner have no "delivered" event — impressions are the exposure base). It slightly overstates the denominator vs delivered. To switch to a **delivered**-based rate, swap the send tables in the `sent_base` for the delivery tables — `email_delivery`, `sms_delivery`, `rcs_delivery`, and push sends minus `pushnotification_bounce` — and keep impressions for in-app/banner. The rest of the query is unchanged.

## Attribution note (precise vs campaign-level)

> **Window rule (ledger D-026, 2026-09-24): an order is credited to the single most recent qualifying send to the same email in the 24 hours before `order_timestamp_utc`, extended to 48 hours for Saturday sends** (stores are closed Sunday). **The window is applied before last touch (D-033, 2026-10-12): only sends that can still qualify compete for an order**, so a newer non-qualifying send (a Sunday automation 30 hours before a Monday order) never knocks out an older qualifying Saturday send. Put the window test in the join, before the `row_number()`, never after it. Attribution channels are email, push, SMS and RCS; content card, banner and in-app are session-gated and never take attribution. Identity bridge is email (D-021). Call the result "last-touch attributed" or "influenced", never "incremental". Any answer using a different window must say so and must not be presented as the same number. Full calculation: `cz-dashboard/docs/decisions/braze-attribution.md`; row: `decisions/DECISIONS.md`.

These templates attribute an engagement to a campaign by matching `program_id` on both sides — correct at campaign / campaign-day grain. For **stricter** attribution (e.g., this open belongs to this exact send), additionally join engagements to sends on `dispatch_id` (and `external_user_id`), available on most tables. For most reporting, `program_id`-level is the right and simpler choice.
