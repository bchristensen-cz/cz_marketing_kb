# Offers, campaign participation, points activity classification

> Part of the `sessionm-loyalty` skill. **Read this when** the question involves offers or rewards, redemption rates, open-offer liability, what a point is worth, campaign participation or achievements, or points issued / redeemed / deducted over time. Column detail: `data_dictionaries/claude.loyalty_offer_usage.md`, `data_dictionaries/claude.loyalty_campaign_participation.md`, `data_dictionaries/claude.loyalty_points_activity.md`.

## Offers and redemption

`offer_kind` splits two populations that behave nothing alike (Aug 2025 – Jul 2026):

| `offer_kind` | Source | Issued | Redeemed | Rate |
|---|---|---|---|---|
| `points_purchase` | member spends points from the reward store | 236,785 | 214,266 | **90.5%** |
| `promotional` | pushed to an audience, no points required | 2,117,210 | 67,386 | **3.2%** |

A points purchase is a deliberate member action, so it nearly always redeems (and `days_to_redeem` is ~0.1 — members redeem essentially immediately). A promotional offer is broadcast: *Birthday Free Dessert* was issued 347,121 times and redeemed 9,668 times (2.8%). **Reporting a single blended redemption rate across both is always wrong.**

The underlying field is `offers.reward_store`, which is a **boolean-as-string** (`'true'`/`'false'`), not a store name. `offer_kind` is the readable form; both are exposed.

### Open offers at face value (added 2026-09-29)

The question "how many open (unredeemed, still redeemable) offers for one root offer, at face value" has arrived monthly from a direct-console account since 2026-07-27, always written against raw `sessionM.user_offers`. Answer it from `loyalty_offer_usage` (asset `open_offers_face_value.sql`).

**Face value is maximum exposure, not expected cost.** Always return the offer's own trailing redemption rate beside it (the redemption-split template, same `root_offer_id`, prior monthly cohorts). Measured 2026-09-29 on `9F5E2C1C-A6F2-4708-BF77-9B5FA46D46CE` (`Free Birthday Meal - Catering Offer`, promotional, $23.50, issued on the 1st of each month): **4,328 open / $101,708 face value**, but every monthly cohort Mar -> Sep 2026 redeemed **0.6% to 0.9%** (25 to 34 of ~3,800 to 4,400), so the expected cost is well under $1,000. Quoting the face figure alone as "liability" overstates it roughly 100x. Which of the two is the accounting liability is a finance / steward call, not settled here; state which one you report. Also note `redemption_end_date` is a DATE on the view (the raw column is a timestamp), so use `>= current_date('America/Denver')`, and `root_offer_id` case varies by source (see `data_dictionaries/claude.order_line_discount_detail.md`), hence `upper()`.

### What a point is worth in dollars (cents per point), by redemption path (added 2026-10-05)

Mined from the steward's 2026-10-02 points-economics session; pattern only, figures not yet in the KB. Template: asset `cents_per_point_by_path.sql`.

The two earned discount types spend points two different ways, so value them separately and never blend them into one rate without saying so.

- **In-cart points** carry the spend on the POS line itself (`points > 0` on every `In-cart Points Redemption` line), so the rate comes from one table: `abs(sum(discount_amount)) / sum(points) * 100`.
- **Reward-store offers** (`offer_kind = 'points_purchase'`) carry the points on the SessionM side (`loyalty_offer_usage.points_spent`) and the dollars on the POS side (`Reward Redemption` lines), joined on `upper(root_offer_id)` (the case bug, see `data_dictionaries/claude.order_line_discount_detail.md`). Restrict the POS dollars to root offers that are `points_purchase`, or the promotional wallet offers (issued free, zero points) put dollars in the numerator with nothing in the denominator.

State these with the answer: **(1)** the `issued_date` lookback (6 months before the redeem window, the steward's choice) bounds the scan but drops any reward bought earlier and redeemed inside the window, so say the lookback; **(2)** the redeem window and the POS window must be the same dates, or points and dollars describe different redemptions; **(3)** monthly `loyalty_points_activity.points_redeemed` (`point_account_name = 'Spendable Points'`) is **redeemed or deducted**; use `points_reward_redeemed` (or `debit_class in ('reward_store_redemption', 'in_cart_redemption')`) for the figure that should equal reward-store plus in-cart points (June 2026: 38.35M of 38.55M), and label the remainder by `debit_class`; **(4)** for a fiscal-year figure use the steward's Oct 1 -> Sep 30 window and say so.

## Campaign participation

`action_category` separates real participation from rules-engine noise:

| `action_category` | Meaning | Use it? |
|---|---|---|
| `achievement_earned` | member completed the achievement | ✅ yes — this is participation |
| `reward_awarded` | member was awarded an offer or points | ✅ yes |
| `rule_evaluated` | the rules engine merely *looked at* an event | ❌ **no** — massive noise |
| `reversed` | achievement forfeited / incentive revoked | for reversals |
| `error` | outcome errored | data-quality checks |

**`rule_evaluated` is not participation.** One campaign (`250619 | Automated | Custom | Push | Points_Earned_Points_Added`) fired 8.2M of these for 140k members in 27 days. Counting them as participation inflates by 30–60x.

Also note:
- The view **drops ~1.1B message-delivery rows** (`platform_processing`, `platform_processed`, `triggered`, `sent`, `platform_dropped`, `platform_deferred`). Message delivery and engagement is Braze's domain — **use the `braze-campaigns` skill**, not this one.
- `campaign_achievements.points` is **0 on all 1,508 rows** upstream, so it is deliberately not exposed. For points awarded by a campaign, use `loyalty_points_activity`.
- Even after filtering to `achievement_earned`, a member fires multiple events per campaign — **always `count(distinct user_id)`** for a participant count, not `count(*)`.

## Points activity classification

`activity_type` derives from `audit_type_bitmask`, which is the **only** reliable classifier:

| `audit_type_bitmask` | `activity_type` | Sign |
|---|---|---|
| 1 | `issued` | positive |
| 2 | `redeemed_or_deducted` | negative |
| 4 | `expired` | negative |
| 16 | `issued_adjustment` | positive, rare (43 rows / 707 points in a recent 2-month window) |

> **`reference_type` is free text, not an enum.** It is exposed as `reference_note` and contains campaign names (`July Protein Stacking Challenge`), support-agent personal names, and ticket reasons (`MISSING ITEMS`, `MADE WRONG`, `Due to a duplicate order incident at the POS…`). Never `group by` it expecting a stable category list, and never filter on it to classify a transaction — use `activity_type`. Support comps are the common trap: a `reference_note = 'cz support team'` literal misses grants logged under an agent's name or a ticket reason, and no canonical support-comp filter exists yet (open steward call, Asana 1221418892660054; seen 2026-12-10).

Bitmask 2 mixes member redemptions with system reversals and manual corrections, which is why the column is named `redeemed_or_deducted`. **Since 2026-10-20 the view splits it** (D-041 in `decisions/DECISIONS.md`): `debit_class` (nine closed values, precedence-ordered rules in the view), `is_reward_redemption` and `points_reward_redeemed`. Measured FY2026 (2025-10-01 → 2026-09-30): real redemptions are 99.3% of debited points (reward store 62.0%, in-cart 37.3%); earn reversals after POS refunds and voids 0.25%; fraud clawbacks 0.13%; migration 0.10%; manual support deductions 0.09%; batch corrections 0.08%; test entries 0.04%. Full table, rules and validation: `data_dictionaries/claude.loyalty_points_activity.md`, "Debit classification".

Use it like this:

- "Points redeemed" = `sum(pa.points_reward_redeemed)`. Split reward store vs in-cart when the question is how members use points; they are different behaviours and tie to different POS discount types.
- Manual support deductions, fraud clawbacks and migration/batch corrections: `group by pa.debit_class` on `pa.activity_type = 'redeemed_or_deducted'`. They are small in points but lumpy in time (the Oct–Nov 2025 end-of-year batch, migration deducts still trickling), so footnote any month they land in rather than smoothing.
- `earn_reversal_pos_refund` / `earn_reversal_void` net against `points_issued`, not against redemptions.
- Exclude `debit_class = 'test_entry'` from any member-facing series and say so (9 members, ~200K points in FY2026).
- The note on an in-cart debit is the **member's own name**, so never try to detect support agents by name; a few hundred members carry the placeholder last name `Update Profile`, which is why those notes read like a correction. They are redemptions.
- `point_offer_mapper` does not link debits to offers (489,074 of 489,075 ids are absent from the ledger); use `loyalty_offer_usage.points_spent` for "which reward".
