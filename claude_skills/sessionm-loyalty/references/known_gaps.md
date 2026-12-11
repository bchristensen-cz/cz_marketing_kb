# Known gaps / not yet answerable

> Part of the `sessionm-loyalty` skill. **Read this when** a question touches store-level loyalty, which reward a debit paid for, tier progression, loyalty transaction spend, or referral/incentive rules, before saying it can be answered.

- **Store-level loyalty attribution.** `user_offers.store_id` is a SessionM retailer store id, not a Brink store number, and the mapping through `sessionM.retailer_stores` (92 rows) is undocumented. Don't answer store-level loyalty questions yet.
- **Which reward a `reward_store_redemption` debit paid for.** `loyalty_points_activity.debit_class` now says *that* and *how* points were redeemed (2026-10-20), but the `REWARD_STORE` debit's `reference_id` GUID matches no offer key and `point_offer_mapper` is unusable (its ids are not in the ledger), so "which reward" still comes from `loyalty_offer_usage.points_spent` joined on member and date.
- **Tier progression history.** `loyalty_user` now exposes catering *lifecycle* (`was_ever_catering_member`, `catering_first_joined_date`, `catering_last_exited_date`, added 2026-07-29), so joins, exits and lapses are answerable. The Silver → Gold → Diamond *movement path* still is not — that needs `sessionM.tier_member_history` unfiltered at tier-level grain.
- **Transaction-level loyalty spend.** `sessionM.transaction_headers` / `transaction_items` / `transaction_discounts` / `transaction_payments` are undocumented. Brink remains the sole financial source of truth — don't compute sales from SessionM.
- **Referral and incentive rule detail.** `incentive_outcomes` has an entirely generic schema (`entity_decimal_1`, `entity_id_1`, `discriminator`) with no dictionary. Out of scope.

Found a gap or a new gotcha? **Don't edit the repo** — log it as an Asana task on the **Claude Data** board titled `KB finding: <short title>` with the query and proposed change.
