# Scope, coverage gaps and clarifications (paid media)

> Part of the `paid-media` skill. **Read it when:** on every media question, before choosing the window; and whenever a store or market media question arrives.

## Always filter the date

**Always filter `business_date`** (or `reach_week`). Both views pass partition pruning through
to the source tables — verified 29× cheaper on a 10-day window. A missing filter scans
everything.

## Coverage gaps (check before any comparison)

**🚨 Never compare to 2024 without checking coverage.** Facebook has **zero rows**
2024-04-11 → 2024-08-31, Google Ads **zero** 2024-04-10 → 2024-11-30, TikTok zero across
May–June 2024, Snapchat begins 2025-11-13, Spotify exists for 44 days only. These are
windsor.ai backfill gaps, not paused campaigns. **The first month with all four continuing
platforms present is 2026-01.** Any YoY that reaches into 2024 must either be refused or
stated as "platform X has no data for N of these months".

**🚨 Google Ads and Snapchat stop at 2026-09-15** (measured 2026-12-04): no rows for either
after that date, and Snapchat reach stops at `reach_week` 2026-09-13. Facebook and TikTok
continue. This is a windsor.ai feed gap, not paused media. Any window reaching past
2026-09-15 covers Facebook and TikTok only: say so in the answer, and check
`max(business_date)` per platform before quoting a cross-platform total.

## Store and market questions — out of scope (D-018)

Ruling: D-018 in [`decisions/DECISIONS.md`](../../../decisions/DECISIONS.md) (steward decision
2026-09-11): **we do not report media by store.** There is no store key anywhere in `edi` —
nothing joins to `store_id` or `store_state` — and none is wanted; building a campaign↔store
mapping is explicitly not on the roadmap. Paid media is answered at chain, platform, campaign
and ad level.

Some campaign and asset-group names happen to contain a city (`Greenfield`, `McKinney`,
`AG-SCHAUMBURG`), and Google campaign names sometimes embed a store number
(`C7 | PMAX | (155) Greenfield, WI | G1`). **Do not turn those into a store rollup.** Facebook,
TikTok and Snapchat names are not consistently store-named, so any such number would cover a
fraction of spend while reading like a complete breakdown — the exact shape of wrong answer this
KB exists to prevent.

When a store or market media question arrives: say media isn't tracked by store, then offer the
cut that is real — by platform, by campaign, or by Google PMax asset group (which is a **campaign
structure**, not a location).

## Pre-query clarification protocol (additions)

On top of `ask-a-data-question`, resolve these before running a media query:

1. **Window**, and check it against the coverage gaps above. If it reaches before 2026-01 or
   past 2026-09-15, name which platforms are missing.
2. **Platforms** — all five, or named ones? Spotify has no conversions; Google and Spotify have no
   reach.
3. **Catering** — include or exclude `Cafe Zupas Catering` (Facebook only)?
4. **Which efficiency metric** — CPM/CTR (delivery) or CPA/ROAS (platform-attributed)? If the
   latter, warn on the attribution wall and, for TikTok, on the maturation lag.

## Known gaps / not yet answerable

- **True incrementality or blended CAC** — platform attribution only; nothing ties a media
  impression to a Brink order.
- **Cross-platform de-duplicated reach or frequency** — no shared audience key.
- **Google Ads and Spotify reach** — no reach tables exist upstream.
- **Restatement behaviour for facebook / google / snapchat / spotify** — only TikTok has a
  snapshot history. Unknown, not zero.
- **Pre-2026 completeness** — see the coverage gaps above. Log any windsor.ai backfill for the
  2024 gaps as a pipeline item, not a query problem.
