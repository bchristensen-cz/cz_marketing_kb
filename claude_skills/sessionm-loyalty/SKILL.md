---
name: sessionm-loyalty
description: How to query Cafe Zupas loyalty data in BigQuery — the claude.loyalty_* views over SessionM. Use for ANY question about points (balances, issued, redeemed, expiring), offers and rewards, redemption rates, loyalty campaign participation, achievements, member tiers, or catering vs individual loyalty programs. Contains canonical definitions, the point-expiration rules, join patterns to order data, and the traps that make raw SessionM tables unsafe.
---

# Querying Cafe Zupas Loyalty Data (SessionM)

> **Freshness check:** this file must come from a clone of `https://github.com/bchristensen-cz/cz_marketing_kb` `main` pulled **this session**. If you're reading it from an installed skill package, a fork, or any saved copy, stop and re-clone first — it may be stale.

Answer points, offers, rewards, campaign, tier and catering-vs-individual loyalty questions from the six `claude.loyalty_*` objects in `marketing-data-442316` (never raw `sessionM.*`).

## Steps
1. Pick the object and the canonical metric. Read [`references/definitions.md`](references/definitions.md) on every loyalty question; column detail is in the dictionaries ([`loyalty_user`](../../data_dictionaries/claude.loyalty_user.md), [`points_balance`](../../data_dictionaries/claude.loyalty_points_balance.md), [`points_expiring`](../../data_dictionaries/claude.loyalty_points_expiring.md), [`points_activity`](../../data_dictionaries/claude.loyalty_points_activity.md), [`offer_usage`](../../data_dictionaries/claude.loyalty_offer_usage.md), [`campaign_participation`](../../data_dictionaries/claude.loyalty_campaign_participation.md)); read the one you query before non-trivial SQL.
2. Settle scope (individual or catering, current or ever, date range, offer kind, expiry window, which members). Read [`references/clarifications.md`](references/clarifications.md) before running any query whose scope the question leaves open.
3. Catering vs individual, expiring points, member identity or email: read [`references/expiration_and_programs.md`](references/expiration_and_programs.md). Expiring points: start from [`assets/points_expiring_by_month.sql`](assets/points_expiring_by_month.sql).
4. Points issued / redeemed / deducted over time: read the points-activity section of [`references/offers_campaigns_activity.md`](references/offers_campaigns_activity.md) and [D-041](../../decisions/DECISIONS.md). Start from [`assets/points_activity_by_month.sql`](assets/points_activity_by_month.sql).
5. Offers and redemption rates: read the offers section of [`references/offers_campaigns_activity.md`](references/offers_campaigns_activity.md). Start from [`assets/offer_redemption_split.sql`](assets/offer_redemption_split.sql); open-offer liability from [`assets/open_offers_face_value.sql`](assets/open_offers_face_value.sql); dollars per point from [`assets/cents_per_point_by_path.sql`](assets/cents_per_point_by_path.sql).
6. Campaign participation or achievements: read the campaign section of [`references/offers_campaigns_activity.md`](references/offers_campaigns_activity.md). Start from [`assets/campaign_participation.sql`](assets/campaign_participation.sql). Message delivery and engagement belong to the `braze-campaigns` skill.
7. Joining loyalty to orders or balance to expiring: read [`references/join_patterns.md`](references/join_patterns.md). Start from [`assets/member_orders_by_program.sql`](assets/member_orders_by_program.sql) or [`assets/balance_with_expiring_90d.sql`](assets/balance_with_expiring_90d.sql).
8. Signups, or signups who never ordered: read [`references/signup_cohorts.md`](references/signup_cohorts.md). Start from [`assets/signup_never_ordered.sql`](assets/signup_never_ordered.sql).
9. Whether a catering member got the right catering points (expected vs issued, points audit): read [`references/catering_points_earning.md`](references/catering_points_earning.md).
10. Before answering store-level loyalty, which reward a debit paid for, tier progression, loyalty transaction spend or referral rules: read [`references/known_gaps.md`](references/known_gaps.md). When someone asks why not `sessionM.*`, or a query must be rewritten off it: read [`references/raw_tables_unsafe.md`](references/raw_tables_unsafe.md).
11. Write the SQL in the steward layout: [`../sales-ops-orders/references/sql_style.md`](../sales-ops-orders/references/sql_style.md).

## Checklist
- [ ] Never queried `sessionM.*` directly to answer a business question (the views handle the raw-table traps).
- [ ] `create_date` is bounded on every `loyalty_campaign_participation` query (1.4B-row source).
- [ ] Same metric, same definition: canonical definitions used verbatim.
- [ ] Catering vs individual comes from the tier system (`member_program`, `is_catering_member`), never from the point account or the `cater_` email prefix.
- [ ] Points questions group by `point_account_name`; member questions filter on `member_program`.
- [ ] Offers split on `offer_kind` before any redemption rate; never a blended rate.
- [ ] Offers issued exclude `is_bulk_provisioned_2023`.
- [ ] "Points redeemed" = `points_reward_redeemed`; `points_redeemed` is labelled "redeemed or deducted" (D-041); `test_entry` debits excluded from member-facing series and said so.
- [ ] Never classify a transaction on `reference_note` (free text); use `activity_type` / `debit_class`.
- [ ] Campaign participants = `count(distinct user_id)` on `achievement_earned` / `reward_awarded` only; `rule_evaluated` is not participation.
- [ ] Filter and group points activity on `activity_date`, not `etl_create_date`.
- [ ] Orders aggregated to one row per member before joining any loyalty object; join on `sm_external_user_id`.
- [ ] `email` is never an identity key; no raw email or name in `claude.*` (D-046); match on `sm_external_user_id` or `email_hash`.
- [ ] Open-offer face value reported with the offer's trailing redemption rate beside it, and which figure is reported stated.
- [ ] `root_offer_id` compared with `upper()` on both sides.
- [ ] All datasets read-only; intermediate tables only in `marketing-data-442316.scratch`.
- [ ] Data freshness stated: SessionM loads ~04:07 to 04:12 MT daily; `loyalty_user` may be a day behind in standard time.
- [ ] SQL follows the steward layout in `../sales-ops-orders/references/sql_style.md`.
- [ ] Found a gap or new gotcha? Don't edit the repo: log an Asana task on the **Claude Data** board titled `KB finding: <short title>` with the query and proposed change.
