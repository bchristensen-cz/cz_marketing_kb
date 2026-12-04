# `claude.loyalty_user`

**One row per SessionM loyalty member.** The identity spine for all `claude.loyalty_*` views — it resolves a SessionM `user_id` to the Cafe Zupas external id used by the order marts, and carries program membership and tier.

| | |
|---|---|
| Type | **Table** since 2026-09-01 (was a view 2026-07-28 → 08-31). No partition column; 1.87M rows (1,865,101 on 2026-12-04), full scans are cheap. Clustered by `sm_external_user_id`, `email_hash`, `member_program` (`claude_pii.loyalty_user`: `sm_external_user_id`, `email`, `member_program`) |
| Refresh | Scheduled query, daily **10:30 UTC** (03:30 MST / 04:30 MDT). The config is UTC-anchored. In daylight time it runs after the 04:07 MT SessionM merge and rows are as of that morning's extract. **In standard time it fires 37 minutes before the merge (since 2026-11-04, when the SessionM merge was moved back to 04:07 MT), so it reads the previous morning's extract** and rows are up to two days behind SessionM. Fix pending: move the config to 11:30 UTC or pin it to America/Denver |
| Grain | **1 row per `sm_external_user_id`** (changed 2026-07-29 — was 1 row per `user_id`; see the duplicate-external-id gotcha) |
| Upstream | `sessionM.users`, `sessionM.external_user_mappings`, `sessionM.tier_member_history`, `sessionM.tier_levels` |
| Build script | `sql/claude.loyalty_user.sql` (moved out of `claude.loyalty_views.sql` 2026-09-01). **Since 2026-10-27 the same script writes two tables: `claude_pii.loyalty_user` (full) first, then this table as `select * except(full_email, email, first_name, last_name)` of it** |
| Created | 2026-07-28 (view); materialized 2026-09-01 |

> **Why it became a table (2026-09-01).** As a view it re-ran three window-function CTEs over ~6.7M raw SessionM rows on every evaluation — ~2.6M slot-ms — and `claude.order_customer` left-joins it for `account_type`, so every order query paid that price whether or not it selected the column (483k slot-ms for a 30-day aggregate; 2.4k after materializing — a 200× reduction, 6.8 s → 0.65 s). SessionM loads once daily, so the view bought no freshness. Post-build grain verified 2026-09-01: 1,800,422 rows = 1,800,047 distinct `sm_external_user_id` + 375 NULL, 0 duplicates.

> **PII boundary (steward rule 2026-10-27, D-046).** `full_email`, `email`, `first_name` and `last_name` are **gone from this table**. `email_hash` replaces the address: `to_hex(sha256(email))` on the cater_-stripped, lower-cased, trimmed address, the same recipe as `claude.order_customer.mapped_email_hash` and `claude.guest_feedback.email_hash`, so all three join on it. `email_domain`, `is_cater_email`, `birthdate`, `zip` and `country` stay. The address and the name live in **`claude_pii.loyalty_user`** (identical grain and keys, all 28 columns) for the five principals granted that dataset; SessionM identity matching, which needs `full_email`, happens there. The five `loyalty_*` views dropped their `email` column the same day; join this table on `user_id` for `email_hash`.

## Columns

| Column | Type | Description |
|---|---|---|
| `user_id` | STRING | SessionM user id (GUID). Primary key. Join key for all other `loyalty_*` views |
| `sm_external_user_id` | INTEGER | Cafe Zupas external id. **Joins to `sales_ops.order_customer.sm_external_user_id`** — verified 100% match. Sourced from `external_user_mappings` where `external_user_id_type = 'cafezupas'`; the most recently updated mapping wins when a member has more than one |
| `player_id` | INTEGER | SessionM internal player id. **Not** the order-mart join key — only ~23% of order-mart ids match it. Present for upstream debugging only |
| `full_email` | STRING | **`claude_pii.loyalty_user` only since 2026-10-27.** The raw SessionM login address, lowercased and trimmed, `cater_` prefix intact. Unique per member. **This is the SessionM identity key** |
| `email_domain` | STRING | Part after the `@` of the address |
| `email` | STRING | **`claude_pii.loyalty_user` only since 2026-10-27.** The address with a leading `cater_` stripped, i.e. the person's real address. **Not unique**: 91,829 rows are stripped and 45,544 addresses are shared by 2+ members (a catering login and the same person's individual account). **Never a join key.** See the catering-alias gotcha |
| `email_hash` | STRING | **New 2026-10-27.** `to_hex(sha256(email))` of the stripped address above; 64 hex chars, never NULL. Joins to `claude.order_customer.mapped_email_hash` and `claude.guest_feedback.email_hash`. Inherits the non-uniqueness of `email`: 1,793,519 distinct hashes on 1,841,046 rows (2026-10-27 build) |
| `is_cater_email` | BOOLEAN | The address starts with `cater_`. A *provisioning* artifact, **not** a membership flag — use `is_catering_member` for that |
| `first_name` | STRING | **`claude_pii.loyalty_user` only since 2026-10-27** |
| `last_name` | STRING | **`claude_pii.loyalty_user` only since 2026-10-27** |
| `birthdate` | DATE | Self-reported. Drives the Birthday Free Dessert offer |
| `zip` | STRING | |
| `country` | STRING | |
| `registered_date` | DATE | From `users.registered_timestamp` — loyalty enrollment date |
| `loyalty_status` | FLOAT | Raw SessionM status code. Semantics undocumented; don't filter on it |
| `registered_application_id` | INTEGER | App the member signed up through. Join to `sessionM.applications` for the name |
| `member_program` | STRING | **`'individual'` / `'catering'` / `'both'` / NULL.** Derived from the tier system — the canonical catering-vs-individual split. NULL = registered but in no current tier system |
| `is_individual_member` | BOOLEAN | Current member of the Cafe Zupas VIP Program |
| `is_catering_member` | BOOLEAN | Current member of the Cafe Zupas Catering Program |
| `catering_tier_name` | STRING | `Silver` / `Gold` / `Diamond`. NULL for individual members |
| `catering_tier_rank` | INTEGER | Numeric rank of the catering tier |
| `catering_tier_joined_date` | DATE | When the member entered their current catering tier |
| `individual_joined_date` | DATE | When the member entered the VIP program |
| `was_ever_catering_member` | BOOLEAN | Has *any* catering tier row, current or exited. 96,461 members vs 96,442 current (2026-12-04 build; 90,124 vs 89,943 on 2026-07-29) |
| `catering_first_joined_date` | DATE | First-ever catering tier join, across all stints |
| `catering_last_exited_date` | DATE | Most recent catering tier exit. **Non-null does not mean lapsed**, 2,869 members had an exit date and 181 were currently out on 2026-07-29 (3,360 and 19 on 2026-12-04); the rest exited and rejoined. For lapsed use `was_ever_catering_member and not is_catering_member` |
| `created_date` | DATE | SessionM record creation |
| `updated_date` | DATE | SessionM record last update |

## Program membership

Membership is read from `tier_member_history` filtered to `exited_at is null` (current membership only):

| `tier_system_id` | Name | `member_program` | Members |
|---|---|---|---|
| `0B6461B8-B1D5-4D81-8C31-2F21A914DE1C` | Cafe Zupas VIP Program | `individual` | 1,684,999 |
| `1D7B47AB-E3FE-4E62-916F-01973964B662` | Cafe Zupas Catering Program | `catering` | 89,940 |
| `23755DBF-29D9-4A7B-AD2E-0E411EDF7815` | `[CATest]` test system | *excluded* | 10 |

Distribution as of 2026-07-28:

| `member_program` | Members | With `sm_external_user_id` |
|---|---|---|
| `individual` | 1,684,999 | 1,684,820 |
| `catering` | 89,940 | 89,931 |
| `both` | 3 | 3 |
| NULL | 766 | 629 |

## Catering account aliases — the `cater_` email prefix

SessionM enforces unique email addresses, so a guest who needs both a personal and a catering account gets the catering one provisioned as `cater_<their address>`. 90,170 users carry the prefix.

It looks like a free, cheap catering flag. **It is not the canonical one.** Concordance against the catering tier system, measured 2026-07-29:

| Segment | Users |
|---|---|
| Both `cater_` email and catering tier | 90,119 |
| `cater_` email only (never enrolled) | 51 |
| Catering tier only (plain email) | 5 |
| Tier row with no `users` record | 10 |
| Neither | 1,685,533 |

99.93% agreement — but the disagreements are not the reason to avoid it. **The prefix measures a different thing.** All 181 members who exited the catering tier still carry the prefix (100%), because nobody rewrites the email on exit. So `is_cater_email` means *was ever provisioned as a catering account*, never *is a catering member*.

Consequences:

- Counting catering customers by prefix **overstates by 232** (181 exited + 51 never enrolled) and misses 5 live members on plain emails.
- The prefix holds no timestamp, so it cannot answer any as-of-date, cohort, or lapse question. Use `catering_first_joined_date` / `catering_last_exited_date`.
- `email` is user-editable in SessionM; tier membership is system-managed. A support agent correcting an address silently flips a prefix-derived flag with no audit trail.

Cost is not a reason to prefer it either: the prefix scan is 45 MB vs 136 MB for the tier read — 3x on a table that is only 342 MB total, both well under a cent. That is why the tier-derived flags are materialised as columns here: the correct definition is now also the cheap one.

**Rule: `is_catering_member` is canonical. `is_cater_email` is a cross-check and an exploration convenience.**

## Gotchas

- **Never use `email` as a match or join key, it is the STRIPPED address (renamed from `email_normalized` 2026-09-01).** 39,500 of the 90,161 stripped catering addresses collide with an existing individual account, that collision is precisely what the prefix exists to prevent. Feeding it into the CRM identity match (key = normalized email) would merge 39,500 catering accounts into personal ones and collapse the two loyalty programs into one person id. Match SessionM identity on `full_email` (or better, `sm_external_user_id`); use `email` for display, comms, and comparing to the order marts' `mapped_email`. `email` and `full_email` exist on `claude_pii.loyalty_user` only; on this table compare `email_hash` to `claude.order_customer.mapped_email_hash`.
- **⚠️ Guidance written before 2026-09-01 that says "match on `email`, not `email_normalized`" now means the opposite of what it says.** Read `email` there as today's `full_email`. Until 2026-10-27 every `loyalty_*` view passed `lu.email` through; since then neither this table nor the views carry an address.
- **Strip the prefix with an anchored regex, never `replace()` or `ltrim()`.** `replace(email,'cater_','')` mangles a legitimate `pat_cater_smith@x.com`; `ltrim(email,'cater_')` strips a *character set*, turning `cater_tracy@x.com` into `y@x.com`. Only `regexp_replace(email, r'^cater_', '')` is safe. Verified: 0 emails contain `cater_` anywhere but the start, 0 double prefixes, 0 prefixed rows missing an `@`.
- **`00000000-0000-0000-DEAD-000000000000` is a tombstone sentinel in `tier_member_history`, not a person.** It carries 61 catering tier events. Excluded in this table; exclude it anywhere you join tier history directly.
- **`member_program` is the catering/individual answer, not `point_account_name`.** The tier system is cleaner (3 members in both systems vs 264 holding both point accounts) and broader (89,940 catering members vs 43,030 with a catering point account — the account only appears once a member has points). See `claude.loyalty_points_balance.md` for the disagreement counts.
- **The VIP program has a single flat tier level** (`Tier Level 1`), so there is no individual-side tier hierarchy to report. Only catering has Silver/Gold/Diamond. Don't offer "tier breakdown" for individual members.
- **`member_program = 'both'` is a data-quality artifact**, not a real state (3 members). Exclude or call it out rather than reporting it as a segment.
- **⚠️ GRAIN CHANGED 2026-07-29 — deduped to one row per `sm_external_user_id`.** The
  `cafezupas_id` CTE always deduped *many mappings → one `user_id`*. The collision was the
  **other direction**: **420 external ids carried two SessionM `user_id`s each** (840 rows;
  1,775,708 total vs 1,774,963 distinct, 325 NULL). Any order-mart join on
  `sm_external_user_id` fanned out and silently broke `order_customer`'s
  one-row-per-`brink_order_id` guarantee. Detector:

  ```sql
  select
    lu.sm_external_user_id
  , count(*) as cnt
  from `marketing-data-442316`.claude.loyalty_user lu
  where 1=1
  and lu.sm_external_user_id is not null
  group by 1
  having count(*) > 1
  ```

  **Tiebreak is `updated_at`, not `created_at`.** `created_at` is identical on both rows in
  most clusters (ext id 94469: both 2023-05-08) so it cannot separate them. `updated_at`
  separates every cluster and picks the live record — the losers are overwhelmingly synthetic
  (**126** `temp-<extid>-2@example.com`, **181** `@privaterelay.appleid.com`). **28 of the 420
  clusters contain a catering row**, so the tiebreak directly decides `is_catering_member`
  for those.

  **Known cost:** all 420 losing `user_id`s have campaign participation, 407 have offer usage,
  198 have points activity. The other `loyalty_*` views LEFT JOIN this one *from the activity
  side*, so those rows survive but their identity columns go NULL — the activity becomes
  **unattributed rather than lost**. Accept this when counting members; be aware of it when
  reconciling activity totals against member counts.

  **The NULL trap in the fix:** BigQuery groups all NULLs into a single partition, so
  `partition by sm_external_user_id` without an escape collapses the 325 users with no
  cafezupas mapping into one row. The build carries `or cz.external_user_id is null` for exactly
  this reason — don't remove it.

- **6,791 members have more than one `cafezupas` external id.** The build picks the most recently updated. If exact identity matters, check `external_user_mappings` directly.
- **Only the `cafezupas` external id type is used** (steward, 2026-07-28). `external_user_mappings` also holds ~1.33M `amperity` rows; they are deliberately not exposed.
- `player_id` looks like a plausible join key and is not one — 48,064 of 211,541 order-mart ids match it by coincidence of range. Use `sm_external_user_id`.

- **The table cannot cover users the upstream extract never sent.** **688 `user_id`s with real loyalty activity have no row in `sessionM.users`** (measured 2026-08-27), so they are absent from `loyalty_user` and from every `loyalty_*` view that joins it. Confirmed at the source: they are missing from the GCS `users` dumps themselves, the 2026-08-17→08-27 dumps loaded 30,155 of 30,155 ids with **0 drops**, and all 688 are absent from those dumps and from every daily dump over 2026-05-20→06-15. 523 have tier history and 500 have point accounts, so they are members, not test rows; 0 appear in `privacy_requests`. Because the `users` extract is delta-only with no full snapshot anywhere in the bucket, **this will not heal on its own**, it needs a SessionM re-export. Their offers still appear in `loyalty_offer_usage` with NULL identity columns.

## Open items

- [ ] `loyalty_status` semantics undocumented — get the code list from SessionM.
- [ ] Tier *progression* (movement between Silver/Gold/Diamond over time) needs the unfiltered `tier_member_history`; catering join/exit dates are now exposed, but the Silver→Gold→Diamond path is not.
- [ ] 51 accounts carry the `cater_` prefix but were never enrolled in the catering tier. 26 are a Nov 2023 bulk-load artifact; the remaining 25 trickle in at 1–4/month through Jul 2026, so something still occasionally provisions the alias without enrolling the tier. All have `loyalty_status = 0` — possibly abandoned registrations. Worth a dev-team question.
- [ ] 10 catering tier rows point at `user_id`s absent from `sessionM.users` — 1 is the DEAD sentinel, 9 are real UUIDs from Apr–Jun 2026. Same class of upstream referential gap as pulse customer 19192. Not ingestion lag (newest is 2026-05-31).
- [ ] 5 members sit in the catering tier with a plain (unprefixed) email, one of which is `test_duplicae@gmail.com`. Confirm whether the other 4 are intentional.
