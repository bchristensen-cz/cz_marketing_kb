# Data Dictionary: `marketing-data-442316.holdout`

Owned holdout assignment for Braze messaging (ledger D-052). Replaces the Braze Global Control Group and Braze-drawn flight holdouts with a draw keyed on the person, not the Braze profile. **Steward-owned. Hashes and Braze ids only, no raw email or phone.** Reporting reads `assignment`; Braze attributes are only the enforcement switch.

Built 2026-11-04. Build scripts: `sql/holdout.ddl.sql` (objects), `sql/holdout.refresh_profile_anchor.sql` (nightly anchor refresh, not yet scheduled).

## The rule

`bucket = mod(int(first 8 hex of sha256('<seed>|<anchor_key>')), 10000)`, 0 to 9999. Holdout when `bucket < holdout_pct * 100`.

- **Seed** = `layer_register.layer_code`: the flight code for a flight (`2611_cottage_cheese`, the same text as the `fl:` name token), `global_<year>` for the global holdout. A different seed per layer makes layers independent (measured 2026-10-30 on 6.9M keys: 5% x 20% overlap 0.996% vs 1.0% expected).
- **Anchor key** (phase 1, email first): `em:` + `to_hex(sha256(lower(trim(email))))`; else `ph:` + sha256 of `+1XXXXXXXXXX`; else `bz:` + braze_id. `em:` anchors equal `concat('em:', claude.order_customer.mapped_email_hash)`, which is how outcomes join.
- Python reference: `int(hashlib.sha256(f"{seed}|{anchor_key}".encode()).hexdigest()[:8], 16) % 10000`. `holdout.bucket('global_fy27', 'em:abc123')` = 1226 in both.

## Objects

| Object | Type | Grain / purpose |
|---|---|---|
| `bucket(seed, anchor_key)` | function | The rule above |
| `email_anchor(email)` | function | `em:` anchor, NULL when blank or no `@` |
| `phone_anchor(phone)` | function | `ph:` anchor; 10 digits get a leading 1, 11 must start with 1; placeholders (`9999999999`, `0000000000`, `1111111111`, `1234567890`, `5555555555`) return NULL |
| `layer_register` | table | One row per layer (global or flight): seed, %, status, dates, audience. `layer_code` never changes once status leaves `planned` |
| `profile_anchor` | table | One row per Braze profile: `braze_id`, `external_id`, `anchor_key`, `anchor_type`. Sticky: set at first sight, upgraded only from `bz`/`ph` to `em` (logged) |
| `anchor_change_log` | table | Every anchor change after first sight |
| `layer_audience` | table | Append-only: who is eligible for each layer before the draw. Global = every `em`/`ph` anchor; flights = the audience snapshot at `freeze_date` |
| `nightly_refresh()` | procedure | The nightly job, see below |
| `refresh_braze_feed()` | procedure | Step 4 of the nightly job: records only changed attribute values in `braze_cdi_state`, payload holding only the changed keys (`sql/holdout.braze_feed.sql`) |
| `braze_cdi_state` | table | One row per Braze profile ever written: last values sent (`synced_global`, `synced_codes`), `payload`, `updated_at`. Flight codes are only ever added |
| `braze_cdi_feed_v` | view | **Braze CDI source**: `updated_at`, `braze_id`, `payload` |
| `write_assignments(layer_code)` | procedure | Appends `assignment` rows for audience anchors that have none yet; rerunning adds nothing. Smoke-tested 2026-11-04 (20,000 anchors at 30%: 30.05% holdout, 0 arm errors, second call added 0 rows) |
| `assignment` | table | Append-only: layer x anchor, bucket, arm, `assigned_at`, `released_at`. The record of truth for reporting |
| `braze_feed_desired` | view | Desired Braze state for active layers: `cz_global_holdout`, `cz_program_holdouts` (flight and test holdout codes), `cz_test_arms` (`<layer_code>:<arm>` for marked test arms, from `test_arm_v`). Only `em`/`ph` profiles with a mark appear; `bz` profiles are never written. Defined in `sql/holdout.braze_feed.sql` (run after `sql/holdout_flights/*`) |
| `test_arm_v` | view | Treatment arms of test layers with `braze_mark`; union each new test layer in here (D-057) |

## Initial load (2026-11-04, from `braze.users`, 4,425,540 profiles)

| anchor_type | Profiles | Anchors | Anchors on 2+ profiles | Profiles sharing an anchor | Max profiles per anchor |
|---|---|---|---|---|---|
| `em` | 1,959,319 | 1,859,149 | 82,339 | 182,509 | 29 |
| `bz` | 2,465,803 | 2,465,803 | 0 | 0 | 1 |
| `ph` | 418 | 417 | 1 | 2 | 2 |

- **182,509 profiles share an email with another profile.** Braze's per-profile draws can split these; the owned draw cannot.
- **`bz` profiles are mostly unmatchable**: 2,152,500 carry a numeric (Pulse) external_id with no email or phone in Braze, and only 2,555 of those map to an email hash through `claude.order_customer.pulse_customer_id` (the backdated-id problem, D-021); 313,295 are web SDK UUIDs. They get a profile-level draw so in-app and banner holdouts stay consistent, but they never enter a read because their orders can't be joined.
- Preview of a 5% `global_2027` draw: `em` 4.98%, `bz` 5.01%.
- `global_2027` was `planned` at this load; it was activated 2026-12-24 (see Layers).

## Gotchas

- **Read outcomes on `em` anchors only**, joined `concat('em:', mapped_email_hash) = anchor_key`. A `bz` or `ph` anchor has no order link.
- **Never change a seed after the freeze.** A one-character change reshuffles everyone.
- **Phone linking is phase 2 and not built.** Two different emails tied by one phone currently get two anchors. Measure the share before building it.
- `braze_feed_desired` is a view of intent, not a sync log. The Braze CDI feed and its change tracking are added when the first custom attribute is created.

## Nightly job

Scheduled query **`holdout nightly refresh`** (config `6b11698d-0000-2513-988d-94eb2c1f3230`, every day 13:30 UTC = 06:30 MST / 07:30 MDT, owner bchristensen@, created 2026-11-04 through the Data Transfer API). It runs `call holdout.nightly_refresh()` (`sql/holdout.nightly_refresh.sql`), which:

1. refreshes `profile_anchor` from `braze.users` (new profiles in, `bz`/`ph` anchors upgraded to `em`),
2. for every `active` layer, appends new audience anchors to `layer_audience`: the global layer takes every `em`/`ph` anchor; a flight runs its `layer_register.audience_sql` for business dates `greatest(start_date, yesterday - 2)` to yesterday (3-day lookback for late identity),
3. calls `write_assignments` for that layer,
4. calls `refresh_braze_feed`, which writes a `braze_cdi_state` row only when a profile's attribute value changes (smoke-tested: 592 profiles on the first run, 0 rewritten on the second; sample payload `{"cz_program_holdouts":["zz_smoke_flight"]}`).

It creates no tables; it appends to `profile_anchor`, `anchor_change_log`, `layer_audience`, `assignment` and `braze_cdi_state`. Every step is rerun-safe (smoke-tested twice in a row on a throwaway active flight 2026-11-04: 5,113 anchors over 3 days, 30.43% holdout, no duplicates, 1,733 Braze profiles behind the holdout anchors; about 1.5 GB per run). Braze reads `braze_cdi_feed_v` through a Cloud Data Ingestion sync keyed on `BRAZE_ID`, scheduled after this job.

**To launch a flight:** set `status = 'active'` and `start_date` = the automation's launch date in `layer_register`. Buyers from that date are drawn the next morning, days before their day-7 email.

## Layers (decisions 2026-11-04)

| layer_code | Type | Holdout | Status | Dates | Braze writes |
|---|---|---|---|---|---|
| `global_2027` | global | 5% | **active, assigned 2026-12-24** | FY2027: 2026-12-28 to 2027-12-26; quarterly reads at fiscal quarter ends | `cz_global_holdout` on `em`/`ph` holdout profiles only: 101,574 on first load. Assigned 2026-12-24: 1,917,515 anchors, 95,590 held out (4.985%); new anchors are drawn nightly. **The attribute enforces nothing by itself:** every non-exempt campaign and canvas needs the filter `cz_global_holdout is not true`. The Braze Global Control Group looked off on 2026-12-24 (no percentage, no exclusion tags) and its export `braze.global_holdout` is empty, so there was no membership to snapshot. **Read on `customer_type = 'person'` only:** kiosk placeholder emails carry anchors too, and one treatment account alone has $37K in 4 weeks, which makes holdout net per person look 10% low. Pre-period balance, people, 2026-11-23 to 12-20, ex catering, stores 1111/999 out: order rate 8.13% holdout vs 8.19% treatment, net $2.94 vs $2.97 per person |
| `2611_item_followup` | flight, automated, no end date | **10%** | **active from 2026-11-05** (automation live 10:00 MT that day) | Email 7 days after purchase unless they bought again recently, so the first emails go out around 2026-11-12 and the Braze attribute must be synced before then | Audience (`audience_sql`, also in `sql/holdout_flights/2611_item_followup.audience.sql`): identified person buyers in `claude.order_lines` of Athlete Bowl, Fall Bacon Grilled Cheese or Italian Sausage Gnocchi Soup, no card-match credit. About 16K buyers a week in October, so roughly 1.6K Braze writes a week at 10%. `cz_program_holdouts` written once per held-out person, never removed. The email step must use "Validate audience at message send". Read per person: entry = qualifying purchase, outcome days 7 to 35, rebuyers in days 1 to 7 dropped from both arms. **Kickoff broadcast to every past buyer is part of this flight**: all-time identified buyers backfilled 2026-11-04 (102,900 people, all history in the order mart through 2026-11-03; 10,292 held out = 10.0%; 11,304 Braze profiles to write), `start_date` moved to 2026-11-04 so the nightly lookback picks up Nov 4. The draft canvas `repeat_buyer_athlete_bowl` (`8516606c`) carries its own Braze Control variant, experiment Control path and `hold out` step; all three must come out before it joins this flight |
| `2611_channel_mix` | **test** (`layer_type = 'test'`), frozen audience, **closed 2026-12-07** (end date 2026-11-30) | 10% holdout plus three treatment arms off the same bucket: 1000-3999 `email_only`, 4000-6999 `push_only`, 7000-9999 `email_push` (view `holdout.channel_mix_arm`) | **active 2026-11-17 to 2026-11-21** (drops Tue / Thu / Sat 10:00 local), frozen 2026-11-16, decision 2026-11-24 | Holdout gets `cz_program_holdouts` `2611_channel_mix`; `email_only` / `push_only` get `cz_test_arms` `2611_channel_mix:email_only` / `:push_only` (D-057); `email_push` is unmarked and, like everyone outside the test, gets both. 95,215 profiles written on the first sync (13,553 holdout, 81,662 arm). Canvas rules: exclude the holdout from entry, exclude `:push_only` from the email step, exclude `:email_only` from the push step. Base: identified person buyers, 365 days, ex catering, email subscribed + opened or clicked in 180 days + no bounce in 6 months, and a push received in the last 60 days (the soup_season canvas gates email on engagement): 128,887 people, arms balanced on the prior 4 weeks (ordered 37.9% to 38.4%). Read: intent to treat by arm, any order in the D-026 window of any drop's scheduled send instant (holdout included). No offers in any drop. SQL `sql/holdout_flights/2611_channel_mix.sql` |
| `2612_push_active` | **test**, `active` (frozen 2026-12-07 ~10:00 MT) | 33.33% holdout plus `push_only` 3333-6665 and `email_only` 6666-9999 (equal thirds) | **approved 2026-12-01**; register row, `push_active_arm` view and `test_arm_v` union deployed 2026-12-01 ; frozen 2026-12-07 ~10:00 MT, early, so the agency could test filters (44,256 people: holdout 14,693, `push_only` 14,771, `email_only` 14,792; 46,626 Braze profiles written; CDI sync triggered by hand): freeze 2026-12-07, drops Tue / Thu / Sat 10:00 local 12-08 to 12-19 (6), decision 12-22 | Follow-up to `2611_channel_mix`, confirming its post hoc push-active cut on a base defined before the draw. Base: identified person buyers, 365 days, ex catering, a push tap in 90 days and email subscribed with no bounce in 6 months, no email-engagement gate (43,655 on 2026-11-30). Primary read fixed before launch: `push_only` vs holdout, order rate, ITT, D-026 window from 10:00 MT, CUPED. Sized for 80% power if the true lift is at least about 80% of 2611's estimate. Both treatment arms are marked in `cz_test_arms`; remove the 2611 exclusions from the canvases. SQL `sql/holdout_flights/2612_push_active.sql` |

**Data point rules that shaped this** (Braze, legacy data point billing): each attribute set costs a data point even when the value is unchanged; setting a whole array costs one; removing or nulling also costs one. So: write only holdout members, sync only changes, never remove flight codes.

## Reads

**2611_item_followup, early read 2026-11-16** (outcome through 2026-11-14, the last day with mature identity; read is for monitoring only, not a decision).

- **Leak check: clean.** 0 held-out people received either flight email (kickoff broadcast `20c4b966` on 2026-11-05: 27,618 treatment profiles; automation `983afbef` from 2026-11-09: 10,867 treatment profiles). 375 sends went to profiles with no flight assignment (email on the profile differs from the order email, or buyer not yet drawn).
- **Kickoff broadcast, past buyers, intent to treat** (treatment 92,608 / holdout 10,292; 10-day window 2026-11-05 to 11-14): order rate 18.36% vs 18.90% (-0.54 pp, z -1.33), net sales per person $5.89 vs $6.15 (z -1.41), bought a flight item 8.55% vs 8.70% (z -0.52). Pre-period (2026-10-26 to 11-04) treatment ordered more (29.16% vs 28.31%, z +1.78, chance imbalance); a CUPED-style adjustment gives about -0.68 pp, z about -1.7. Raw difference-in-differences (-1.38 pp, z -2.48) over-corrects because pre and post ordering correlate only about 0.2 per person; do not quote it.
- **Why it can't show a lift yet:** only 29.8% of the treatment arm received the broadcast, so a 10% lift on recipients is about 3% on the whole arm, against a smallest detectable lift of about 6% on order rate and 8% on net sales.
- **Restricted to past buyers who received any Braze email in October 2026** (both arms, decided before the send): treatment 80,775 / holdout 8,948, so the rule kept 87% of past buyers and raised broadcast reach only from 29.8% to 34.2%. Order rate 19.68% vs 20.27% (raw z -1.32; CUPED -0.72 pp, -3.5%, z -1.63, 95% CI -1.58 to +0.15 pp); net sales per person $6.31 vs $6.62 (CUPED -4.2%, z -1.41); bought a flight item 9.13% vs 9.42% (z -0.92). Smallest detectable lift unchanged (about 6% on order rate). "Received an email" is too broad a reach proxy: the broadcast's own audience was gated by an "Engaged Email" decision split, so the next proxy to try is engagement (open or click) in the 180 days before the send.
- **Automation:** too early. People who bought on or after 2026-11-04 are drawn nightly (about 1,500 a day, about 10% held out); their outcome window is day 7 to day 35 after purchase.
- Braze Global Control Group members could not be excluded because `braze.global_holdout` is empty (see its dictionary entry). They are spread evenly across both arms, so this dilutes the read but does not bias it.

**2611_channel_mix, pooled read 2026-11-30** (5 registered drops, outcome through 2026-11-28; layer left `active`, not closed).

- **Register extended 2026-11-23** to two weeks. Drops and send instants (MT): 11/17 10:58 `soup_season` (`c8d875d1`), 11/19 10:01 `holiday_bucket_list` (`fa2cb4da`), Sat 11/21 00:00 `fall_bacon_grilled_cheese` (`cc48a22c`), 11/23 00:00 `last_chance_fall_sips` (`b0e019fa`), 11/27 10:18 `last_chance_soup` (`bfe24d4e`). **A 6th canvas, Sat 11/28 00:00 `football_rivalry_week` (`bbeab036`), also enforced the arm rules but is not in the register notes**; it is left out of the headline and shown as a sensitivity.
- **A 7th canvas, Mon 11/30 `467a4cc6-ce6c-4684-9ab0-db0a53e39edb`, also enforced the arm rules** (email: 0 holdout, 0 `push_only`; push: 0 holdout, 0 `email_only`); not in the pooled read. The two 12/1 canvases (`bcff42a1`, `ef1dde3e`) went to every arm, holdout included.
- **Leak check: clean.** 0 holdout profiles on any test canvas; 0 test emails to `push_only`; 0 test pushes to `email_only`. Two email-only broadcasts went to every arm, holdout included, in proportion (11/18 `bowls_repeat` `9a0ada6b`, 11/24 `thankful_for_you` `1e31a032`): symmetric, so no bias, but "push only" means "no test email", not "no email".
- **Maturity:** `mapped_email_hash` rate normal through 2026-11-28 (11/27 Black Friday 48.4%, 11/28 51.7%), so all windows are complete.
- **Balance:** prior 4 weeks (10/19 to 11/15) order rate 37.9% to 38.4% across arms, but net sales per person ran 2.6% to 3.8% higher in treated arms than holdout ($14.74 / $14.91 / $14.76 vs $14.36). Headline is CUPED-adjusted on the pre-period (theta net 0.078, order 0.103).
- **Result (ITT, order in any drop's D-026 window, CUPED):** holdout 12,800 people, 8.97% order rate, $2.37 net per person.

| Arm vs holdout | Order rate | z | Net per person | z |
|---|---|---|---|---|
| `email_only` (38,504) | +0.23 pp (+2.6%) | 0.80 | +$0.164 (+6.9%) | 1.67 |
| `push_only` (38,731) | +0.19 pp (+2.1%) | 0.65 | +$0.047 (+2.0%) | 0.49 |
| `email_push` (38,852) | +0.41 pp (+4.5%) | 1.41 | +$0.138 (+5.8%) | 1.44 |

  Arm vs arm: `email_push` vs `email_only` +1.9% orders (z 0.86), -1.0% net (z -0.36); `email_only` vs `push_only` +4.8% net (z 1.64). **Nothing is significant.** Direction: email carries the effect; push adds little alone or on top of email, consistent with the pooled channel-value read. Unadjusted, adding 11/28 moves `email_only` net to z 2.13; not robust given the pre-period imbalance, do not quote.
- **MDE at this size:** about 9% on order rate and 12% on net sales vs holdout. The 11/21 Saturday drop carries most of the gap (holdout 1.73% vs 1.86% to 2.07%); single drops are too noisy to read.
- **Drops needed** (assumes the observed effect is the true one and drops add roughly independent information, so SE falls with the square root of drops; the observed effect is likely inflated, so treat these as minimums). Total drops, including the 5 run:

| Comparison | Drops to reach z 1.96 | Drops for 80% power |
|---|---|---|
| `email_only` vs holdout, net | 7 | 14 |
| `email_only` vs `push_only`, net | 7 | 15 |
| `email_push` vs holdout, net | 9 | 19 |
| `email_push` vs holdout, order rate | 10 | 20 |
| `email_push` vs `email_only` (does push add to email), order rate | 26 | 53 |
| `push_only` vs holdout, net | 80 | 163 |

  The holdout (10%) is the bottleneck for every vs-holdout row; arm-vs-arm rows are limited by the 30% arms and the small gaps between them.
- **Send instants are local-time sends.** The 00:00 MT first sends on 11/21, 11/23 and 11/28 are the earliest time zones; push `local_event_datetime` is 10:00 to 13:00 for nearly every send. Re-run with every window starting 10:00 MT (2026-11-30): `email_only` +$0.173 net (+7.3%), `push_only` +$0.047, `email_push` +$0.141, order rates within 0.05 pp of the table above. Conclusion unchanged; use 10:00 local (or the person's own send instant) for future drops.
- **Why push trails (diagnosis 2026-11-30, `push_only` arm):**
  - **Reach:** push went to about 32.9K of 38.7K people per drop (85%) versus 98% for email (37.5K delivered). The 60-day "received a push" gate proves a send, not a live device, and tokens churned after the freeze.
  - **No delivery signal:** Braze logs push sends to APNs/FCM, not deliveries; bounces were only 24 to 56 people per drop. iOS keeps a valid token when notifications are turned off in Settings, so those sends look normal. Only 61 iOS devices carry `push_token_foreground_push_disabled = true`.
  - **iOS devices mostly dormant:** of 43.4K devices sent the 11/17 push, 38.1K are iOS. Only 22% of those iOS devices (8,540) tapped any push since 2026-08-01, versus 34% on Android; 28,336 iOS devices had no token state change in 13 months.
  - **Tap rate per send:** iOS 0.75% (11/17) falling to about 0.47% (11/27, 11/28); Android 0.9% to 1.9%. Per person, push taps were 0.6% to 1.1% of people sent versus email human opens 5.8% to 7.4% and email clicks 0.19% to 0.28%.
  - **Engagement is not the gap:** 35.5% of the `push_only` arm tapped a push in the 180 days before the freeze, versus 16.5% who clicked an email, so the base is not push-averse. Push loses on reach and attention, not audience: one ephemeral banner at 10:00 local against an email that sits in the inbox for the whole window.
- **Re-cut by push activity (2026-11-30, post hoc, not pre-registered).** Push-active = any push tap on any of the person's Braze profiles 2026-08-18 to 2026-11-16 (90 days to the freeze, so defined before treatment and fair to every arm): 30,814 of 128,887 people (23.9%). Windows start 10:00 MT; CUPED within segment. Pre-period order rate balanced (push-active 48.3% to 49.6%, inactive 34.5% to 35.0%).

| Segment, arm vs holdout | Order rate | z | Net per person | z |
|---|---|---|---|---|
| Push-active: holdout base (3,171) | 11.47% | | $3.05 | |
| Push-active: `email_only` (9,109) | +1.04 pp (+9.1%) | 1.59 | +$0.27 (+8.9%) | 1.25 |
| Push-active: `push_only` (9,267) | +1.18 pp (+10.3%) | 1.81 | +$0.19 (+6.3%) | 0.88 |
| Push-active: `email_push` (9,267) | +1.01 pp (+8.8%) | 1.54 | +$0.33 (+11.0%) | 1.51 |
| Push-inactive: holdout base (9,629) | 8.17% | | $2.16 | |
| Push-inactive: `email_only` (29,395) | +0.07 pp (+0.9%) | 0.22 | +$0.15 (+6.8%) | 1.35 |
| Push-inactive: `push_only` (29,464) | -0.09 pp (-1.1%) | -0.27 | +$0.005 (+0.2%) | 0.05 |
| Push-inactive: `email_push` (29,585) | +0.26 pp (+3.1%) | 0.81 | +$0.09 (+4.0%) | 0.81 |

  Read: **where push lands, it matches email** (push-active `push_only` vs `email_only`: +1.1% orders z 0.29, -2.4% net z -0.50); **where it doesn't, push does nothing** and email still carries about +7% net. The whole-arm push gap is the 76% of the base with no push taps. Both channels together do not beat either alone in either segment (push-active `email_push` vs `email_only` -0.3% orders, +1.9% net). Nothing here is significant (push-active n is small); treat as direction for a pre-registered follow-up, e.g. gate push sends or a push test arm on push activity.
- SQL: drop windows from the canvas send instants above, outcomes on `claude.order_customer` (person, ex catering, stores 1111/999 out), joined `concat('em:', mapped_email_hash) = holdout.channel_mix_arm.anchor_key`.
