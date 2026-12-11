---
name: sessionm-loyalty
description: How to query Cafe Zupas loyalty data in BigQuery — the claude.loyalty_* views over SessionM. Use for ANY question about points (balances, issued, redeemed, expiring), offers and rewards, redemption rates, loyalty campaign participation, achievements, member tiers, or catering vs individual loyalty programs. Contains canonical definitions, the point-expiration rules, join patterns to order data, and the traps that make raw SessionM tables unsafe.
---

# Querying Cafe Zupas Loyalty Data (SessionM)

> **Freshness check:** this file must come from a clone of `https://github.com/bchristensen-cz/cz_marketing_kb` `main` pulled **this session**. If you're reading it from an installed skill package, a fork, or any saved copy, stop and re-clone first — it may be stale.

> **🆕 New 2026-07-28.** The `claude.loyalty_*` views are the first loyalty marts. Before this, loyalty questions had no approved table and were either unanswered or improvised from raw `sessionM.*`. Any query written against `sessionM.*` directly should be rewritten against these views.

Project: `marketing-data-442316`. Six approved objects in the `claude` dataset: five views and one daily-rebuilt table (`loyalty_user`):

| Object | Grain | Use for |
|---|---|---|
| `claude.loyalty_points_balance` | 1 row per member per point account | "What's the current balance?", total outstanding liability |
| `claude.loyalty_points_expiring` | 1 row per member per expiry date | "What's about to expire?", expiration forecasting |
| `claude.loyalty_points_activity` | 1 row per point transaction | Points issued / redeemed / expired over time |
| `claude.loyalty_offer_usage` | 1 row per offer issued to a member | Offer and reward redemption rates |
| `claude.loyalty_campaign_participation` | 1 row per campaign event | Campaign participation, achievements earned, rewards awarded |
| `claude.loyalty_user` | 1 row per loyalty member | Identity spine, program membership, tiers |

Column docs in `data_dictionaries/`: one file per view. Read them before writing non-trivial queries.

## Hard rules (consistency guarantees)

1. **Never query `sessionM.*` directly** to answer a business question. The raw tables carry the traps listed under [Why the raw tables are unsafe](#why-the-raw-tables-are-unsafe) — a stored balance column that overstates by 32.7M points, a 24.8M-row bulk-provisioning artifact, a free-text field that looks like an enum, and a correlation table that is two months stale. These views handle all of them.
2. **Always bound `create_date` on `loyalty_campaign_participation`.** The underlying `sessionM.campaign_activity` is ~1.4 **billion** rows / 140 GB. It is partitioned on `create_date`; an unbounded query scans the lot. The other five views are small enough (11.6M–33M rows) that a date filter is good practice but not a cost cliff.
3. **Same metric, same definition.** Use the canonical definitions below verbatim.
4. **Catering vs individual comes from the tier system** — never from the point account, and never from the `cater_` email prefix. See [Program membership](#program-membership-catering-vs-individual) and [The `cater_` email prefix](#the-cater_-email-prefix-is-not-a-membership-flag).
5. **Split offers on `offer_kind` before quoting any redemption rate.** A blended rate is meaningless. See [Offers](#offers-and-redemption).
6. **All datasets are read-only.** If you need to materialize intermediate results, create them ONLY in `marketing-data-442316.scratch` (7-day auto-expiry).
7. SessionM loads once a day, about 04:07 to 04:12 MT, so the five views are as of that morning and `loyalty_user` is as of its own daily build (see `claude.loyalty_user.md`; in standard time that build runs before the load and is a day behind). `etl_create_date` on `loyalty_points_activity` is the load partition; `activity_date` is the business date, **filter and group on `activity_date`**, not `etl_create_date`.

## Canonical metric definitions

| Metric | Definition |
|---|---|
| Current points balance | `sum(current_balance)` from `loyalty_points_balance`. This is the authoritative figure — it comes from SessionM's own account record |
| Outstanding points liability | `sum(current_balance)` from `loyalty_points_balance`, no filter. ~597M points as of 2026-07-28 |
| Lifetime points earned | `sum(lifetime_points)` from `loyalty_points_balance` |
| Points issued | `sum(points_issued)` from `loyalty_points_activity` |
| Points redeemed | `sum(points_reward_redeemed)` from `loyalty_points_activity` (`is_reward_redemption`, i.e. `debit_class in ('reward_store_redemption', 'in_cart_redemption')`). `sum(points_redeemed)` is the older all-debits total and must be labelled "redeemed or deducted" (rule 2026-10-20) |
| Points expired | `sum(points_expired)` from `loyalty_points_activity` (`activity_type = 'expired'`) |
| Points expiring in a window | `sum(points_expiring)` from `loyalty_points_expiring` where `expires_on between @start and @end` |
| Active loyalty member | a row in `loyalty_user` with `member_program is not null` |
| Members with a balance | `count(distinct user_id)` from `loyalty_points_balance` where `current_balance > 0` |
| Offers issued | `count(*)` from `loyalty_offer_usage`, **`and not is_bulk_provisioned_2023`** |
| Offers redeemed | `countif(is_redeemed)` from `loyalty_offer_usage` |
| Redemption rate | `countif(is_redeemed) / count(*)` **split by `offer_kind`** — never blended |
| Campaign participants | `count(distinct user_id)` from `loyalty_campaign_participation` where `action_category in ('achievement_earned','reward_awarded')` |
| Expected catering points (audit) | Catering orders only, `ceil(net_sales - fees - givex-paid food)` (Givex pays tips and fees first, remainder prorated across food and tax), no credit for orders with no `sm_external_user_id`, compared to the program-year catering ledger. Full rules and SQL: [references/catering_points_earning.md](references/catering_points_earning.md) |

## Point expiration rules (business rules, steward 2026-07-28)

These are **business rules from the steward**, validated against actual sweep events (lots earned April 2025 were swept 2026-05-01, exactly as the rule predicts):

- **Individual (`Spendable Points`)** — expire **one year from the end of the month earned**. A member who earns on 2026-02-01 and one who earns on 2026-02-28 *both* expire on 2027-02-28.
  `expires_on = date_add(last_day(earned_date, month), interval 1 year)`
- **Catering (`Catering Spendable Points`)** — expire annually at **end of day November 30**.
- **SessionM sweeps on the day *after* `expires_on`** — a batch job on the 1st of the following month. So the ledger debit lands on `expires_on + 1 day`, exposed as `sessionm_sweep_date`. A row with `is_past_due_not_yet_swept = true` is due but not yet removed; it still counts in `current_balance`.

`loyalty_points_expiring` computes this by **FIFO-allocating debits against credit lots**, because SessionM exposes no per-lot expiry date. This reconciles to `current_balance` exactly for **99.46%** of members and to within **0.07%** in total. Do not try to rebuild it from `points_remaining` — see below.

> **Do not use the stored `sessionM.user_point_transactions.points_remaining`.** It is not reliably decremented: summed across credit lots it gives **628.6M** points against an actual balance of **595.9M** — a 32.7M (5.5%) overstatement. `sum(point_modification)` is the field that reconciles (99.8% of accounts). This is exactly the kind of trap the view exists to hide.

## Program membership (catering vs individual)

**Use `member_program` from `loyalty_user`, which derives from the SessionM tier system.** The two live systems:

| `tier_system_id` | Name | `member_program` | Members | Tier levels |
|---|---|---|---|---|
| `0B6461B8-B1D5-4D81-8C31-2F21A914DE1C` | Cafe Zupas VIP Program | `individual` | 1,767,752 (2026-12-04) | one flat level |
| `1D7B47AB-E3FE-4E62-916F-01973964B662` | Cafe Zupas Catering Program | `catering` | 96,439 (2026-12-04) | Silver / Gold / Diamond |
| `23755DBF-29D9-4A7B-AD2E-0E411EDF7815` | `[CATest]` test system | *excluded* | 10 | — |

Membership requires `exited_at is null` (current membership only) — the view already applies this.

**Why not the point account?** A member should never hold both point accounts, and it's *nearly* true — but the tier system is both cleaner and broader:

- Only **3** members sit in both tier systems, vs **264** holding both point accounts.
- **89,940** catering members by tier vs **43,030** holding a catering point account. The point account only materializes once a member has points, so the account undercounts membership by half.
- Tier and account agree for **99.8%** of members with a balance. Known disagreements: 259 catering-tier members hold a Spendable account, 14 individual-tier members hold a Catering account, ~1,930 balance-holders have no tier membership at all.

So: **`member_program` answers "who is a catering member"; `point_account_name` answers "which bucket are these points in."** They are not interchangeable. For points questions, group by `point_account_name`; for member questions, filter on `member_program`.

## The `cater_` email prefix is not a membership flag

SessionM enforces unique email addresses, so a guest needing both a personal and a catering account gets the catering one provisioned as `cater_<their address>`. 90,170 users carry it. It is tempting as a cheap catering flag — resist it.

Concordance with the catering tier system (2026-07-29):

| Segment | Users |
|---|---|
| Both `cater_` email and catering tier | 90,119 |
| `cater_` email only (never enrolled) | 51 |
| Catering tier only (plain email) | 5 |
| Tier row with no `users` record | 10 |

99.93% agreement — but agreement is not the point. **The prefix measures a different thing.** All **181** members who exited the catering tier still carry the prefix — 100% of them — because nothing rewrites the email on exit. `is_cater_email` therefore means *was ever provisioned as a catering account*, never *is a catering member*.

What that costs you if you use it as the definition:

- Catering member counts come out **232 too high** (181 exited + 51 never enrolled) and miss 5 live members who have plain emails.
- No timestamp lives in a string, so **every as-of-date, cohort, and lapse question becomes unanswerable**. Use `catering_first_joined_date` / `catering_last_exited_date` on `loyalty_user`.
- `email` is editable by support and by guests; tier membership is system-managed. A corrected address silently flips a prefix-derived flag, with no audit trail.

Cost is not a tiebreaker either — 45 MB for the prefix scan vs 136 MB for the tier read, on a 342 MB table. Both under a cent. The tier-derived flags are materialised as columns on `loyalty_user` precisely so the correct definition is also the cheap one.

**Use `is_catering_member` (current) and `was_ever_catering_member` (ever). Treat `is_cater_email` as a cross-check only.**

Two related traps:

- **Since 2026-10-27 (D-046) `claude.loyalty_user` has no `full_email`, `email`, `first_name` or `last_name`, and the five `loyalty_*` views have no `email` column.** `email_hash` (sha256 of the stripped address, hex) and `email_domain` remain; the address and the name live in `claude_pii.loyalty_user`, readable only by the customer-service and pipeline principals listed in `data_dictionaries/claude_pii.md`. A standard session answers "who is this member" with `sm_external_user_id` / `user_id` and routes the name lookup to customer service.
- **`email` is never an identity key (renamed 2026-09-01, it is the old `email_normalized`, `cater_` stripped).** 39,500 of the 90,161 stripped catering addresses collide with a real individual account, the exact collision the prefix exists to prevent; 45,544 `email` values are shared by 2+ members. Match SessionM identity on `sm_external_user_id` or `full_email` (the old `email`, prefix intact; `claude_pii.loyalty_user` only); use `email` (on `claude_pii.loyalty_user` only) for display and outbound comms; in a standard session compare `email_hash` to `claude.order_customer.mapped_email_hash`. `email_normalized` no longer exists, selecting it errors.
- **`catering_last_exited_date` being non-null does not mean lapsed.** 2,869 members had an exit date but only 181 were out on 2026-07-29 (19 out on 2026-12-04); the rest exited and rejoined. Lapsed = `was_ever_catering_member and not is_catering_member`.

## Offers and redemption

`offer_kind` splits two populations that behave nothing alike (Aug 2025 – Jul 2026):

| `offer_kind` | Source | Issued | Redeemed | Rate |
|---|---|---|---|---|
| `points_purchase` | member spends points from the reward store | 236,785 | 214,266 | **90.5%** |
| `promotional` | pushed to an audience, no points required | 2,117,210 | 67,386 | **3.2%** |

A points purchase is a deliberate member action, so it nearly always redeems (and `days_to_redeem` is ~0.1 — members redeem essentially immediately). A promotional offer is broadcast: *Birthday Free Dessert* was issued 347,121 times and redeemed 9,668 times (2.8%). **Reporting a single blended redemption rate across both is always wrong.**

The underlying field is `offers.reward_store`, which is a **boolean-as-string** (`'true'`/`'false'`), not a store name. `offer_kind` is the readable form; both are exposed.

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

Bitmask 2 mixes member redemptions with system reversals and manual corrections, which is why the column is named `redeemed_or_deducted`. **Since 2026-10-20 the view splits it**: `debit_class` (nine closed values, precedence-ordered rules in the view), `is_reward_redemption` and `points_reward_redeemed`. Measured FY2026 (2025-10-01 → 2026-09-30): real redemptions are 99.3% of debited points (reward store 62.0%, in-cart 37.3%); earn reversals after POS refunds and voids 0.25%; fraud clawbacks 0.13%; migration 0.10%; manual support deductions 0.09%; batch corrections 0.08%; test entries 0.04%. Full table, rules and validation: `data_dictionaries/claude.loyalty_points_activity.md`, "Debit classification".

Use it like this:

- "Points redeemed" = `sum(pa.points_reward_redeemed)`. Split reward store vs in-cart when the question is how members use points; they are different behaviours and tie to different POS discount types.
- Manual support deductions, fraud clawbacks and migration/batch corrections: `group by pa.debit_class` on `pa.activity_type = 'redeemed_or_deducted'`. They are small in points but lumpy in time (the Oct–Nov 2025 end-of-year batch, migration deducts still trickling), so footnote any month they land in rather than smoothing.
- `earn_reversal_pos_refund` / `earn_reversal_void` net against `points_issued`, not against redemptions.
- Exclude `debit_class = 'test_entry'` from any member-facing series and say so (9 members, ~200K points in FY2026).
- The note on an in-cart debit is the **member's own name**, so never try to detect support agents by name; a few hundred members carry the placeholder last name `Update Profile`, which is why those notes read like a correction. They are redemptions.
- `point_offer_mapper` does not link debits to offers (489,074 of 489,075 ids are absent from the ledger); use `loyalty_offer_usage.points_spent` for "which reward".

## SQL style (steward rule 2026-07-23, extended 2026-07-29, 2026-08-20 and 2026-08-21 — MANDATORY)

Same as `sales-ops-orders` — read that section for the full rules and a worked example. In short: fully qualified table names with **backticks around the project only** (`` `marketing-data-442316`.claude.loyalty_user lu ``, never the whole path) **and** an alias on every single column reference (even in single-table queries); lowercase except where a schema name or compared literal needs case; leading commas each followed by one space, one column per line with **the first field flush with `select` rather than indented** and **`from` / `group by` / `order by` values kept on the keyword line**, **exactly one space before `as` (no alignment padding, and none inside a `case` either)**, and **a `case` broken across lines with its `when` / `else` branches indented one tab once it has 2+ `when`s**; `where 1=1` first, then one `and` per line; each join with `on` lined up beneath it and one extra indent per successive join — joins and multi-branch `case` branches are the only indented lines in a query. Fixed aliases: `order_customer` → `oc`, `order_lines` → `ol`.

## Join patterns

**Loyalty → order data.** The join key is `sm_external_user_id`, which every loyalty view carries and which matches `claude.order_customer.sm_external_user_id` (verified 100%, 211,541 of 211,541 distinct ids in a two-month window):

```sql
with member_orders as (
select
oc.sm_external_user_id
, count(*) as orders
, sum(oc.net_sales) as net_sales
from `marketing-data-442316`.claude.order_customer oc
where 1=1
and oc.business_date between @start and @end
and oc.customer_type = 'person'
and oc.sm_external_user_id is not null
group by 1
)
select
lu.member_program
, count(*) as members
, sum(mo.orders) as orders
, round(sum(mo.net_sales), 2) as net_sales
from `marketing-data-442316`.claude.loyalty_user lu
	join member_orders mo
	on mo.sm_external_user_id = lu.sm_external_user_id
where 1=1
group by 1
```

Aggregate orders to one row per member **before** joining any loyalty object. Joining orders straight to `loyalty_points_balance` repeats the balance once per order and repeats `net_sales` for members with two point-account rows (fixed here 2026-12-04).

> `external_user_mappings` also holds `amperity` ids, but Cafe Zupas uses **only** the `cafezupas` type (steward, 2026-07-28). The views expose only that one; don't reintroduce amperity.

**Balance → expiring** (same grain on member + account):

```sql
select
lb.user_id
, lb.current_balance
, sum(le.points_expiring) as expiring_next_90d
from `marketing-data-442316`.claude.loyalty_points_balance lb
	left join `marketing-data-442316`.claude.loyalty_points_expiring le
	on le.user_id = lb.user_id
	and le.point_account_name = lb.point_account_name
	and le.expires_on between current_date('America/Denver')
		and date_add(current_date('America/Denver'), interval 90 day)
where 1=1
and lb.current_balance > 0
group by 1,2
```

## Signup cohorts: "who joined and never ordered" (added 2026-09-14)

**`registered_date` is the signup date and it lives on `claude.loyalty_user`.** Nobody had used it,
so the question "contacts created in week W who have not ordered" was being answered by reading
`pulse.customers.created_at` directly — a wall breach, observed twice on 2026-09-11 07:09 MT
(current-year arm plus a `date_sub(current_date(), interval 364 day)` YoY arm). It does not need the
raw table. The whole thing runs inside `claude.*` for **~0.1 GiB**:

```sql
with signups as (
select
lu.sm_external_user_id as cust_id
, date_trunc(lu.registered_date, week(monday)) as wk
from `marketing-data-442316`.claude.loyalty_user lu
where 1=1
and lu.registered_date between @start and @end
and lu.sm_external_user_id is not null
and lu.is_cater_email = false
)
, ordered as (
select distinct oc.mapped_cust_id as cust_id
from `marketing-data-442316`.claude.order_customer oc
where 1=1
and oc.business_date between @start and current_date('America/Denver')
and oc.mapped_cust_id is not null
and oc.customer_type = 'person'
and oc.is_catering = false
)
select
s.wk as week_start
, count(*) as signups
, countif(o.cust_id is null) as never_ordered
, round(100 * countif(o.cust_id is null) / count(*), 1) as pct_never_ordered
from signups s
	left join ordered o
	on o.cust_id = s.cust_id
group by 1
order by 1
```

Measured 2026-09-14 over the ten weeks to 2026-09-13: **25.2% – 31.4% never ordered**, rising
through the window (2026-07-06 week 26.2% of 3,642 → 2026-09-07 week 31.4% of 5,141).

Three things to say when you use it:

- **`registered_date` is a LOYALTY signup, not a Pulse contact.** Over those same ten weeks
  `loyalty_user.registered_date` runs **2% to 17% above** `pulse.customers` non-catering contacts
  with a non-null email (5,703 vs 4,858 in the newest week), and the gap is widest on the newest
  week. Different populations with different filters — call the series "loyalty signups" and do not
  present it as the Pulse contact roster. A true contact-roster series still needs
  `pulse.customers` exposed in `claude` (Asana 1217792657112397); until then, say so rather than
  crossing the wall.
- **The newest weeks are right-censored** exactly like a repeat rate. A member who registered on
  Friday has had two days to place an order, so their "never ordered" share is inflated by the
  measurement, not by behaviour. The rising trend above is partly this. Truncate the cohort list
  to weeks that have had the full exposure you are claiming, and say which exposure you used —
  same rule as the repeat-rate section in `sales-ops-orders`.
- **`created_date` is not `registered_date`**, though they agree on ~99.9% of rows
  (5,699 of 5,703 in the newest week). Use `registered_date` for signup cohorts.

`sm_external_user_id` ↔ `order_customer.mapped_cust_id` is the join — same id space (see the join
patterns above). `is_cater_email = false` drops catering-provisioned aliases; if the question is
about catering accounts, use `is_catering_member` instead, never the email prefix.

## Validated query templates

**Points expiring by month:**

```sql
select
pe.point_account_name
, format_date('%Y-%m', pe.expires_on) as expiry_month
, count(distinct pe.user_id) as members
, round(sum(pe.points_expiring)) as points_expiring
from `marketing-data-442316`.claude.loyalty_points_expiring pe
where 1=1
and pe.expires_on between current_date('America/Denver')
	and date_add(current_date('America/Denver'), interval 6 month)
group by 1,2
order by 1,2
```

**Points issued vs redeemed vs expired by month:**

```sql
select
format_date('%Y-%m', pa.activity_date) as month
, pa.point_account_name
, round(sum(pa.points_issued)) as points_issued
, round(sum(pa.points_redeemed)) as points_redeemed
, round(sum(pa.points_expired)) as points_expired
, count(distinct pa.user_id) as active_members
from `marketing-data-442316`.claude.loyalty_points_activity pa
where 1=1
and pa.activity_date between @start and @end
group by 1,2
order by 1,2
```

**Offer redemption, correctly split:**

```sql
select
ou.offer_kind
, ou.offer_name
, ou.points_required
, count(*) as times_issued
, countif(ou.is_redeemed) as times_redeemed
, round(100 * countif(ou.is_redeemed) / count(*), 1) as redemption_rate_pct
, countif(ou.is_expired_unredeemed) as expired_unredeemed
from `marketing-data-442316`.claude.loyalty_offer_usage ou
where 1=1
and ou.issued_date between @start and @end
and not ou.is_bulk_provisioned_2023
group by 1,2,3
order by times_redeemed desc
```

**Open (unredeemed, still redeemable) offers for one root offer, at face value** (added 2026-09-29; the question has arrived monthly from a direct-console account since 2026-07-27, always written against raw `sessionM.user_offers`):

```sql
select
ou.offer_name
, ou.offer_kind
, ou.discount_amount
, count(*) as open_offers
, round(sum(ou.discount_amount), 2) as face_value
, max(ou.redemption_end_date) as last_window_close
from `marketing-data-442316`.claude.loyalty_offer_usage ou
where 1=1
and ou.issued_date > date_sub(current_date('America/Denver'), interval 90 day)
and upper(ou.root_offer_id) = upper(@root_offer_id)
and ou.redemption_end_date >= current_date('America/Denver')
and not ou.is_redeemed
and not ou.is_bulk_provisioned_2023
group by 1,2,3
```

⚠️ **Face value is maximum exposure, not expected cost.** Always return the offer's own trailing redemption rate beside it (the redemption-split template above, same `root_offer_id`, prior monthly cohorts). Measured 2026-09-29 on `9F5E2C1C-A6F2-4708-BF77-9B5FA46D46CE` (`Free Birthday Meal - Catering Offer`, promotional, $23.50, issued on the 1st of each month): **4,328 open / $101,708 face value**, but every monthly cohort Mar -> Sep 2026 redeemed **0.6% to 0.9%** (25 to 34 of ~3,800 to 4,400), so the expected cost is well under $1,000. Quoting the face figure alone as "liability" overstates it roughly 100x. Which of the two is the accounting liability is a finance / steward call, not settled here; state which one you report. Also note `redemption_end_date` is a DATE on the view (the raw column is a timestamp), so use `>= current_date('America/Denver')`, and `root_offer_id` case varies by source (see the `order_line_discount_detail` dictionary), hence `upper()`.

**What a point is worth in dollars (cents per point), by redemption path** (added 2026-10-05, mined from the steward's 2026-10-02 points-economics session; pattern only, figures not yet in the KB):

The two earned discount types spend points two different ways, so value them separately and never blend them into one rate without saying so.

- **In-cart points** carry the spend on the POS line itself (`points > 0` on every `In-cart Points Redemption` line), so the rate comes from one table: `abs(sum(discount_amount)) / sum(points) * 100`.
- **Reward-store offers** (`offer_kind = 'points_purchase'`) carry the points on the SessionM side (`loyalty_offer_usage.points_spent`) and the dollars on the POS side (`Reward Redemption` lines), joined on `upper(root_offer_id)` (the case bug, see the `order_line_discount_detail` dictionary). Restrict the POS dollars to root offers that are `points_purchase`, or the promotional wallet offers (issued free, zero points) put dollars in the numerator with nothing in the denominator.

```sql
with sm as (
select
upper(ou.root_offer_id) as root_offer_id
, round(sum(ou.points_spent)) as points_spent
, count(*) as redemptions
from `marketing-data-442316`.claude.loyalty_offer_usage ou
where 1=1
and ou.issued_date between date_sub(@start, interval 6 month) and @end
and ou.redeem_date between @start and @end
and ou.is_redeemed
and ou.offer_kind = 'points_purchase'
and not ou.is_bulk_provisioned_2023
group by 1
)
, pos as (
select
upper(dd.root_offer_id) as root_offer_id
, round(sum(dd.discount_amount), 2) as discount_amount
from `marketing-data-442316`.claude.order_line_discount_detail dd
where 1=1
and dd.business_date between @start and @end
and dd.discount_type = 'Reward Redemption'
group by 1
)
, in_cart as (
select
round(sum(dd.discount_amount), 2) as discount_amount
, sum(dd.points) as points
from `marketing-data-442316`.claude.order_line_discount_detail dd
where 1=1
and dd.business_date between @start and @end
and dd.discount_type = 'In-cart Points Redemption'
)
select
'reward_store' as path
, sum(sm.points_spent) as points
, round(sum(pos.discount_amount), 2) as discount_amount
, round(safe_divide(abs(sum(pos.discount_amount)), sum(sm.points_spent)) * 100, 3) as cents_per_point
from sm
	left join pos
	on pos.root_offer_id = sm.root_offer_id
union all
select
'in_cart'
, ic.points
, ic.discount_amount
, round(safe_divide(abs(ic.discount_amount), ic.points) * 100, 3)
from in_cart ic
```

State these with the answer: **(1)** the `issued_date` lookback (6 months before the redeem window, the steward's choice) bounds the scan but drops any reward bought earlier and redeemed inside the window, so say the lookback; **(2)** the redeem window and the POS window must be the same dates, or points and dollars describe different redemptions; **(3)** monthly `loyalty_points_activity.points_redeemed` (`point_account_name = 'Spendable Points'`) is **redeemed or deducted**; use `points_reward_redeemed` (or `debit_class in ('reward_store_redemption', 'in_cart_redemption')`) for the figure that should equal reward-store plus in-cart points (June 2026: 38.35M of 38.55M), and label the remainder by `debit_class`; **(4)** for a fiscal-year figure use the steward's Oct 1 -> Sep 30 window and say so.

**Campaign participation (noise excluded, date-bounded):**

```sql
select
cp.campaign_name
, cp.campaign_type
, cp.action_category
, count(distinct cp.user_id) as members
from `marketing-data-442316`.claude.loyalty_campaign_participation cp
where 1=1
and cp.create_date between @start and @end
and cp.action_category in ('achievement_earned','reward_awarded')
group by 1,2,3
order by members desc
```

## Pre-query clarification protocol

Settle these before running a loyalty query. Don't ask about items already fixed by the question.

1. **Individual or catering?** These are separate programs with separate expiration rules and wildly different sizes (1.77M vs 96k members, 2026-12-04). If the question doesn't say, ask, or report both split by `member_program` / `point_account_name` and say so.
2. **Current or ever, for catering membership?** `is_catering_member` = in the tier today (96,442); `was_ever_catering_member` = ever (96,461), both on the 2026-12-04 build. For "how many catering customers do we have" the answer is current. Say which you used.
3. **Date range.** Never assume. For balances, "current" means as-of-now (the views read the live account record).
4. **Offers: which kind?** If someone asks for "redemption rate," ask whether they mean reward-store purchases, promotional offers, or both split out. Never return a blended number.
5. **"Points expiring" — by when?** Anchor the window explicitly. Also state whether you're including `is_past_due_not_yet_swept` rows.
6. **"Members" — which population?** All registered (`loyalty_user`), those with a balance, or those with recent activity? These differ by hundreds of thousands.

## Why the raw tables are unsafe

Documented so nobody re-derives them the hard way:

| Trap | Detail |
|---|---|
| `points_remaining` overstates | Sums to 628.6M vs an actual 595.9M balance (+5.5%). Not reliably decremented |
| `user_offers` 2023 bulk load | 24.8M of 33.1M rows landed in 2023 when the catalog was mass-provisioned to every member. Flagged as `is_bulk_provisioned_2023` |
| `user_offers` mixes DATE and TIMESTAMP | **`create_date` is DATE; `acquire_date`, `redeem_date`, `redemption_start_date`, `redemption_end_date`, `created_at`, `last_updated_at` are all TIMESTAMP** (verified 2026-08-17). `date_diff(redeem_date, create_date, day)` fails with `No matching signature for function DATE_DIFF … Unable to coerce type TIMESTAMP to expected type DATE` — the steward's own session burned three attempts on it 2026-08-15, and the two failing variants read as correct. Days-to-redeem is `date_diff(date(uo.redeem_date), uo.create_date, day)`: wrap the TIMESTAMP in `date()`, and put it **first** so the argument order matches the answer you want (later minus earlier). Also note `select *` on this table bills **8.4 GiB** — name your columns |
| `reference_type` looks like an enum | Free text: agent names, ticket reasons, campaign names. Hundreds of distinct values, unstable |
| `reward_store` is not a store | Boolean-as-string separating two populations with 90.5% vs 3.2% redemption |
| `point_operation_correlation` is stale | Max `created_at` is 2026-05-28 for Deposit/Spend, 2026-05-01 for Expiration — roughly two months behind. Do not use it for recent periods. The views don't depend on it |
| `campaign_activity` is 1.4B rows / 140 GB | ~1.1B of it is message delivery that duplicates Braze. Always partition-filter |
| `campaign_achievements.points` is dead | 0 on all 1,508 rows |
| Test objects in reference tables | `[CATest]` / `[SMTest]` point accounts and a `[CATest]` tier system. All excluded by the views |
| Duplicate account rows | 9 user/point-account pairs have >1 row in `user_point_accounts`. The view sums them and flags via `is_duplicate_source_row` |
| `tier_member_history` tombstone id | `00000000-0000-0000-DEAD-000000000000` carries 61 catering tier events and is not a person. Excluded by `loyalty_user`; exclude it anywhere you join tier history directly |
| Users missing from `sessionM.users` | **688 `user_id`s / 5,011 `user_offers` rows have activity but no row in `sessionM.users`** (measured 2026-08-27, `create_date < current_date() -1`; 0.045% of 1,518,699 offer users). **Verified against the GCS source files, not inferred:** they are absent from the `users` extract itself. Every one of the 30,155 distinct ids in the 2026-08-17→08-27 dumps is present in `sessionM.users` — **0 load drops** — and all 688 orphans are absent from those same dumps, and from the 27 daily dumps covering 2026-05-20→06-15. They are real members: **523** have `tier_member_history` rows, **500** have `user_point_accounts` and `user_point_transactions`, **0** appear in `privacy_requests` (so not deletions) and **0** in `external_user_mappings` (so no `sm_external_user_id`). Concentrated in 2026-07 (**367 of 688** by first offer month). Consequence: `claude.loyalty_offer_usage` left-joins `loyalty_user`, so their offer rows survive with **NULL identity** — any inner join, email filter or `member_program` filter drops them silently. Supersedes the earlier "9 catering tier rows with no user" note, which was the same defect seen through one tier |
| The `users` extract is delta-only — nothing self-heals | Each daily dump in `gs://sessionm/prod_datadumps/<date>/users/` is **12–18k rows** — a rolling ~7–9 day `updated_at` window — not a 1.8M-row snapshot, and **no full snapshot exists anywhere in the bucket** (the oldest dump, 2023-03-08, is 211 bytes). `sessionM.users` (1,796,806 rows, all distinct, `created_at` from 2023-05-08) is therefore an accumulation of deltas, so **a user the upstream extract skips once is missing permanently** and cannot be repaired from GCS — it needs a re-export from SessionM. Whole days can also be absent: **no dump at all on 2026-05-31**, and no ETL run on 2026-08-22 (visible as a gap in the `etl_time` values carried inside later files) |

## Known gaps / not yet answerable

- **Store-level loyalty attribution.** `user_offers.store_id` is a SessionM retailer store id, not a Brink store number, and the mapping through `sessionM.retailer_stores` (92 rows) is undocumented. Don't answer store-level loyalty questions yet.
- **Which reward a `reward_store_redemption` debit paid for.** `loyalty_points_activity.debit_class` now says *that* and *how* points were redeemed (2026-10-20), but the `REWARD_STORE` debit's `reference_id` GUID matches no offer key and `point_offer_mapper` is unusable (its ids are not in the ledger), so "which reward" still comes from `loyalty_offer_usage.points_spent` joined on member and date.
- **Tier progression history.** `loyalty_user` now exposes catering *lifecycle* (`was_ever_catering_member`, `catering_first_joined_date`, `catering_last_exited_date`, added 2026-07-29), so joins, exits and lapses are answerable. The Silver → Gold → Diamond *movement path* still is not — that needs `sessionM.tier_member_history` unfiltered at tier-level grain.
- **Transaction-level loyalty spend.** `sessionM.transaction_headers` / `transaction_items` / `transaction_discounts` / `transaction_payments` are undocumented. Brink remains the sole financial source of truth — don't compute sales from SessionM.
- **Referral and incentive rule detail.** `incentive_outcomes` has an entirely generic schema (`entity_decimal_1`, `entity_id_1`, `discriminator`) with no dictionary. Out of scope.

Found a gap or a new gotcha? **Don't edit the repo** — log it as an Asana task on the **Claude Data** board titled `KB finding: <short title>` with the query and proposed change.
