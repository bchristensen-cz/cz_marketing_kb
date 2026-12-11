# Loyalty objects, canonical metric definitions, freshness

> Part of the `sessionm-loyalty` skill. **Read this on every loyalty question**, before writing SQL. Column-level detail lives in the dictionaries (`data_dictionaries/claude.loyalty_*.md`), one per object; read the one you query before writing non-trivial SQL.

> **New 2026-07-28.** The `claude.loyalty_*` views are the first loyalty marts. Before this, loyalty questions had no approved table and were either unanswered or improvised from raw `sessionM.*`. Any query written against `sessionM.*` directly should be rewritten against these views.

## The six approved objects

Project: `marketing-data-442316`. Six approved objects in the `claude` dataset: five views and one daily-rebuilt table (`loyalty_user`):

| Object | Grain | Use for |
|---|---|---|
| `claude.loyalty_points_balance` | 1 row per member per point account | "What's the current balance?", total outstanding liability |
| `claude.loyalty_points_expiring` | 1 row per member per expiry date | "What's about to expire?", expiration forecasting |
| `claude.loyalty_points_activity` | 1 row per point transaction | Points issued / redeemed / expired over time |
| `claude.loyalty_offer_usage` | 1 row per offer issued to a member | Offer and reward redemption rates |
| `claude.loyalty_campaign_participation` | 1 row per campaign event | Campaign participation, achievements earned, rewards awarded |
| `claude.loyalty_user` | 1 row per loyalty member | Identity spine, program membership, tiers |

## Cost and freshness

- **Always bound `create_date` on `loyalty_campaign_participation`.** The underlying `sessionM.campaign_activity` is ~1.4 **billion** rows / 140 GB. It is partitioned on `create_date`; an unbounded query scans the lot. The other five views are small enough (11.6M–33M rows) that a date filter is good practice but not a cost cliff.
- SessionM loads once a day, about 04:07 to 04:12 MT, so the five views are as of that morning and `loyalty_user` is as of its own daily build (see `data_dictionaries/claude.loyalty_user.md`; in standard time that build runs before the load and is a day behind).
- `etl_create_date` on `loyalty_points_activity` is the load partition; `activity_date` is the business date, **filter and group on `activity_date`**, not `etl_create_date`.
- All datasets are read-only. If you need to materialize intermediate results, create them ONLY in `marketing-data-442316.scratch` (7-day auto-expiry).

## Canonical metric definitions

Use these verbatim. Same metric, same definition.

| Metric | Definition |
|---|---|
| Current points balance | `sum(current_balance)` from `loyalty_points_balance`. This is the authoritative figure — it comes from SessionM's own account record |
| Outstanding points liability | `sum(current_balance)` from `loyalty_points_balance`, no filter. ~597M points as of 2026-07-28 |
| Lifetime points earned | `sum(lifetime_points)` from `loyalty_points_balance` |
| Points issued | `sum(points_issued)` from `loyalty_points_activity` |
| Points redeemed | `sum(points_reward_redeemed)` from `loyalty_points_activity` (`is_reward_redemption`, i.e. `debit_class in ('reward_store_redemption', 'in_cart_redemption')`). `sum(points_redeemed)` is the older all-debits total and must be labelled "redeemed or deducted" (rule 2026-10-20, D-041 in `decisions/DECISIONS.md`) |
| Points expired | `sum(points_expired)` from `loyalty_points_activity` (`activity_type = 'expired'`) |
| Points expiring in a window | `sum(points_expiring)` from `loyalty_points_expiring` where `expires_on between @start and @end` |
| Active loyalty member | a row in `loyalty_user` with `member_program is not null` |
| Members with a balance | `count(distinct user_id)` from `loyalty_points_balance` where `current_balance > 0` |
| Offers issued | `count(*)` from `loyalty_offer_usage`, **`and not is_bulk_provisioned_2023`** |
| Offers redeemed | `countif(is_redeemed)` from `loyalty_offer_usage` |
| Redemption rate | `countif(is_redeemed) / count(*)` **split by `offer_kind`** — never blended |
| Campaign participants | `count(distinct user_id)` from `loyalty_campaign_participation` where `action_category in ('achievement_earned','reward_awarded')` |
| Expected catering points (audit) | Catering orders only, `ceil(net_sales - fees - givex-paid food)` (Givex pays tips and fees first, remainder prorated across food and tax), no credit for orders with no `sm_external_user_id`, compared to the program-year catering ledger. Full rules and SQL: the skill's `catering_points_earning.md` reference |
