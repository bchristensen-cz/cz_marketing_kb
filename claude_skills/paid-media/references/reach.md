# Reach (`claude.ad_reach_weekly`)

> Part of the `paid-media` skill. **Read it when:** any question about reach, frequency or "how many people saw".
> Column docs are canonical in [`data_dictionaries/claude.ad_reach_weekly.md`](../../../data_dictionaries/claude.ad_reach_weekly.md).

`claude.ad_reach_weekly` (alias **`rch`**) is 1 row per platform / campaign / reach level /
**week**, for facebook, snapchat and tiktok only. Always filter `reach_week`.

Reach is deduplicated **within one (platform, campaign, reach_week)** and nowhere else. Ad-set
reach summed to the campaign exceeds campaign reach on 159 of 647 facebook campaign-weeks.
Consequences:

- Always filter `rch.reach_level = 'campaign'` (or `'ad_set'`) — never both.
- Use `avg(rch.reach)` or `max(rch.reach)` per campaign. **`sum(rch.reach)` is always wrong.**
- "How many people did we reach this quarter" **cannot be answered** — there is no
  de-duplicated cross-campaign or multi-week figure. Say so and offer per-campaign weekly reach.
- `reach_week` is the **Sunday that starts** a Sun–Sat reach week; the CZ week is Mon–Sun labelled
  by its Sunday. They are offset by a day and never align with sales weeks.
- No Google Ads or Spotify reach exists. Frequency (impressions ÷ reach) can only be computed for
  facebook, snapchat and tiktok, and only within a campaign-week.
- Snapchat reach stops at `reach_week` 2026-09-13 (windsor.ai feed gap, measured 2026-12-04).
