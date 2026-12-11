# Point expiration and program membership (catering vs individual)

> Part of the `sessionm-loyalty` skill. **Read this when** the question involves expiring points, catering vs individual members or points, catering membership counts, lapsed catering members, or member identity / email.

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

Related traps:

- **Since 2026-10-27 (D-046 in `decisions/DECISIONS.md`) `claude.loyalty_user` has no `full_email`, `email`, `first_name` or `last_name`, and the five `loyalty_*` views have no `email` column.** `email_hash` (sha256 of the stripped address, hex) and `email_domain` remain; the address and the name live in `claude_pii.loyalty_user`, readable only by the customer-service and pipeline principals listed in `data_dictionaries/claude_pii.md`. A standard session answers "who is this member" with `sm_external_user_id` / `user_id` and routes the name lookup to customer service.
- **`email` is never an identity key (renamed 2026-09-01, it is the old `email_normalized`, `cater_` stripped).** 39,500 of the 90,161 stripped catering addresses collide with a real individual account, the exact collision the prefix exists to prevent; 45,544 `email` values are shared by 2+ members. Match SessionM identity on `sm_external_user_id` or `full_email` (the old `email`, prefix intact; `claude_pii.loyalty_user` only); use `email` (on `claude_pii.loyalty_user` only) for display and outbound comms; in a standard session compare `email_hash` to `claude.order_customer.mapped_email_hash`. `email_normalized` no longer exists, selecting it errors.
- **`catering_last_exited_date` being non-null does not mean lapsed.** 2,869 members had an exit date but only 181 were out on 2026-07-29 (19 out on 2026-12-04); the rest exited and rejoined. Lapsed = `was_ever_catering_member and not is_catering_member`.
