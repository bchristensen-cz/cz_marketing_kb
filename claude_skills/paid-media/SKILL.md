---
name: paid-media
description: How to answer paid-media questions — spend, impressions, clicks, CPM, CTR, CPA, ROAS and reach across Facebook/Meta, Google Ads, TikTok, Snapchat and Spotify — using claude.ad_spend_daily and claude.ad_reach_weekly. Use whenever a question says spend, media, ads, advertising, campaign performance, channel, CPM, CPC, CTR, CPA, ROAS, reach, frequency, impressions, PMax, or names an ad platform. Owns the 2024 coverage gaps, the TikTok conversion-maturation lag, the platform-attribution wall, and the reach non-additivity rule.
---

# Paid media (`claude.ad_spend_daily`, `claude.ad_reach_weekly`)

> **Freshness check:** this file must come from a clone of `https://github.com/bchristensen-cz/cz_marketing_kb` `main` pulled **this session**. If you're reading it from an installed skill package, a fork, or any saved copy, stop and re-clone first — it may be stale.

Spend, delivery, platform-attributed efficiency and reach across facebook, google_ads, snapchat, spotify and tiktok. Two approved views: `claude.ad_spend_daily` (alias **`ads`**, daily) and `claude.ad_reach_weekly` (alias **`rch`**, weekly reach). The `edi.*` tables are steward-only.

## Steps
1. Read [`references/scope_and_gaps.md`](references/scope_and_gaps.md) on every question: the per-platform coverage gaps (2024 holes, Google Ads and Snapchat stop 2026-09-15), the store/market wall (D-018), the clarification forks and known gaps.
2. Read [`references/platforms.md`](references/platforms.md) before writing SQL: platform labels, the catering account, what `conversions` / `conversion_value` mean, the TikTok maturation lag, and how structure differs by platform (PMax, Spotify).
3. Read the dictionary before anything non-trivial: [`claude.ad_spend_daily.md`](../../data_dictionaries/claude.ad_spend_daily.md), [`claude.ad_reach_weekly.md`](../../data_dictionaries/claude.ad_reach_weekly.md), source profile [`edi.paid_media_sources.md`](../../data_dictionaries/edi.paid_media_sources.md).
4. For reach or frequency, read [`references/reach.md`](references/reach.md) first.
5. Start from a template: [`assets/channel_scorecard.sql`](assets/channel_scorecard.sql) (platform scorecard), [`assets/top_campaigns.sql`](assets/top_campaigns.sql) (campaigns on one platform), [`assets/spend_vs_sales.sql`](assets/spend_vs_sales.sql) (spend beside sales, chain-wide by date).
6. Write SQL in the steward layout: read [`../sales-ops-orders/references/sql_style.md`](../sales-ops-orders/references/sql_style.md) before the first SQL of the session.
7. In the answer, name the platforms missing from the window, label conversion value "platform-reported", and state the pull date for TikTok conversions.

## Checklist
- [ ] `business_date` (or `reach_week`) filtered on every query.
- [ ] No comparison into 2024 without per-platform coverage checked; missing platforms named (first full month 2026-01).
- [ ] Windows past 2026-09-15 stated as Facebook and TikTok only; `max(business_date)` per platform checked before a cross-platform total.
- [ ] TikTok CPA/ROAS not quoted on a window ending in the last 3 days; pull date stated; other platforms' restatement treated as unknown, not zero.
- [ ] `conversions` = the platform purchase metric; never mixed with `all_conversions`.
- [ ] Conversion value labelled platform-reported; never summed across platforms, compared to Brink sales, or called incremental.
- [ ] Never `where spend > 0`.
- [ ] Reach never summed; one `reach_level` only; no cross-campaign or multi-week reach figure.
- [ ] Media never reported by store or market (D-018); campaign names with cities are not a store rollup; offer platform / campaign / PMax asset group instead.
- [ ] "Meta" = `platform = 'facebook'`, resolved out loud; `Cafe Zupas Catering` account excluded (and said) for core media.
- [ ] Google by ad group uses `asset_group` for PMax (or the coalesce, labelled); Spotify kept out of CPA/ROAS.
- [ ] Spend beside sales is aggregated to date first, called correlation, never ROAS.
- [ ] SQL follows the steward layout in `sales-ops-orders/references/sql_style.md`; fixed aliases `ads`, `rch`.
