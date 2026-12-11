# Platforms: labels, metric definitions, structure differences

> Part of the `paid-media` skill. **Read it when:** on every media question, before writing SQL.
> Column docs, with every figure measured, are canonical in [`data_dictionaries/claude.ad_spend_daily.md`](../../../data_dictionaries/claude.ad_spend_daily.md) and the source profile [`data_dictionaries/edi.paid_media_sources.md`](../../../data_dictionaries/edi.paid_media_sources.md).

`claude.ad_spend_daily` (alias **`ads`**) is 1 row per platform / account / campaign / ad group /
ad / asset group / **day**: spend, impressions, clicks, conversions, conversion value, CPM, CTR,
CPC, CPA, ROAS. New 2026-09-11: the `edi` dataset had been live since 2024 with **zero**
documentation, and spend / ROAS / channel questions were unanswerable from the KB (Asana
1216803727477024). The underlying `edi.*` tables are **steward-only**, like `sales_ops.*`;
business media questions run on the two `claude` views.

## Which platform label to use

`platform` values are `facebook`, `google_ads`, `snapchat`, `spotify`, `tiktok`. Users say "Meta"
and "Facebook" for the same thing — both mean `platform = 'facebook'`. Resolve the term out loud
in the answer.

**Catering media hides inside Facebook.** `account_name = 'Cafe Zupas Catering'` carries $6,871
across 2026-02-06 → 2026-06-02; everything else on Facebook is `Cafe Zupas`. Unlike the order
marts there is **no `is_catering` flag** — if the question is about core (non-catering) media,
exclude that account and say you did.

## Metric definitions and traps

- **`conversions` means the platform's purchase metric, always.** facebook `actions_purchase`,
  google `conversions`, snapchat `transactions`, tiktok `conversions`. `all_conversions` is not
  exposed: it duplicates the purchase metric on 100% of facebook/snapchat/tiktok rows, and on
  Google it is a ~6× larger figure including store visits and calls. Never mix the two in one
  comparison.
- **🧱 Conversion value is platform-attributed, not revenue.** Each platform measures it with its
  own pixel and its own lookback, they double count each other, and none of it reconciles to
  `claude.order_customer.net_sales`. Always label it "platform-reported". **Never add
  `conversion_value` across platforms and compare it to Brink sales**, and never call any of it
  incremental.
- **Never filter `where spend > 0`.** 1,211 Facebook rows have zero spend, impressions and clicks
  but carry genuine late-attributed conversions and revenue. Filter on dates and dimensions.
- **🚨 TikTok conversions are not final for about a week.** 52.6% of a day's eventual
  conversions are visible one day later, 82.3% after two, 88.0% after seven and still climbing.
  Spend is final immediately. So: don't quote TikTok CPA or ROAS on a window ending within the
  last 3 days, and say what date the numbers were pulled — `tiktok_daily` restates in place, so
  the same query returns different TikTok conversions a week later. The other four platforms
  have no snapshot table, so their restatement behaviour is **unmeasured — don't assume it's
  zero**.

## Structure differs by platform — don't write one shape for all five

| | facebook | google_ads | snapchat | spotify | tiktok |
|---|---|---|---|---|---|
| `objective` | ✅ | — (`campaign_type` instead) | always NULL | always NULL | ✅ |
| `ad_group` | ✅ | ✅ except PMax | ✅ | ✅ (`ad_set` upstream) | ✅ |
| `asset_group` | — | ✅ PMax only | — | — | — |
| `link_clicks` | ✅ | — | — | — | — |
| `adds_to_cart`, `landing_page_views` | ✅ | — | — | — | ✅ |
| `conversions`, `conversion_value` | ✅ | ✅ | ✅ | — | ✅ |

**Google Performance Max is 85% of Google rows and $359k of $422k spend.** On PMax rows
`ad_group` and `ad_name` are NULL and `asset_group` carries the structure. A "by ad group"
breakdown of Google therefore drops almost all of it — use `asset_group` for PMax, or group by
`coalesce(ads.ad_group, ads.asset_group)` and say which is which.

**Spotify carries spend, impressions and clicks only** — no conversions at all. It cannot appear
in a CPA or ROAS comparison; show it in spend/CPM tables and note the exclusion.

## Spend next to sales (the attribution wall)

Spend has no store key, so the only honest join to sales is **chain-wide by date**. Aggregate each
side to the date grain first, then join — never join the views row to row (template
`spend_vs_sales.sql`). This is a **correlation, not attribution**. Say that in the answer. Do not
divide net sales by spend and call it ROAS.
