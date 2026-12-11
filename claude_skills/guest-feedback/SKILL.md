---
name: guest-feedback
description: How to query Cafe Zupas guest feedback in BigQuery — the claude.guest_feedback* and claude.online_reviews views over Tattle. Use for ANY question about guest complaints, surveys, ratings, incidents and recovery, store replies, contact-form requests (points, account, coupons, catering), public Google / Yelp / Grubhub reviews, or looking up what one guest has told us. Built for customer service first.
---

# Querying Guest Feedback (Tattle)

> **Freshness check:** this file must come from a clone of `https://github.com/bchristensen-cz/cz_marketing_kb` `main` pulled **this session**. If you're reading it from an installed skill package, a fork, or any saved copy, stop and re-clone first.

Guest complaints, surveys, ratings, incidents and recovery, store replies, contact-form requests and public reviews, built for customer service first. Five approved views in `claude` (project `marketing-data-442316`):

| View | Grain | Use for |
|---|---|---|
| `claude.guest_feedback` | 1 row per survey | Who wrote in, which store, form type, rating, comment, whether the store replied |
| `claude.guest_feedback_snapshots` | survey x category | Food Quality / Accuracy / Speed / Hospitality / Online Ordering ratings and per-category comments (experience surveys only) |
| `claude.guest_feedback_answers` | survey x question | Every non-PII answer, when `request_type` / `comment` is not enough |
| `claude.guest_feedback_daily` | store x day | Volume, average rating, recovery funnel by store and week |
| `claude.online_reviews` | 1 row per public review | Google / Yelp / Grubhub / Bing / Apple reviews and the store's public reply |

## Steps
1. Read [`references/feedback_rules.md`](references/feedback_rules.md) on every question (the hard rules, including the five unmapped 2026 stores). Column docs for all five views: [`data_dictionaries/claude.guest_feedback.md`](../../data_dictionaries/claude.guest_feedback.md); read it before a non-trivial query.
2. Resolve feedback kind, date basis and store. Read [`references/clarifications.md`](references/clarifications.md) before running a query.
3. Start from the matching recipe:
   - one guest's history: [`assets/guest_lookup.sql`](assets/guest_lookup.sql) (read [`references/recipes_notes.md`](references/recipes_notes.md) first for the hash joins and phone lookup)
   - the order behind a survey: [`assets/order_behind_survey.sql`](assets/order_behind_survey.sql)
   - open complaints at a store: [`assets/open_complaints_store.sql`](assets/open_complaints_store.sql)
   - contact-form request mix: [`assets/contact_form_mix.sql`](assets/contact_form_mix.sql)
   - category ratings by store: [`assets/category_ratings_by_store.sql`](assets/category_ratings_by_store.sql)
   - recovery funnel by week: [`assets/recovery_funnel_by_week.sql`](assets/recovery_funnel_by_week.sql)
   - unanswered negative public reviews: [`assets/unanswered_negative_reviews.sql`](assets/unanswered_negative_reviews.sql)
4. Write SQL in the steward layout: read [`../sales-ops-orders/references/sql_style.md`](../sales-ops-orders/references/sql_style.md) before the first SQL of the session.
5. If the question needs identity beyond hashes, item-level feedback, review text outside Google/Grubhub, or the "satisfied" rollup, read [`references/known_gaps.md`](references/known_gaps.md) and log a `KB finding:` task; do not improvise.

## Checklist
- [ ] Never query `tattle.*` for a business question; read the `claude.guest_feedback*` / `claude.online_reviews` views (D-042).
- [ ] Tattle 91 / 92 / 96 / 97 / 99 (NULL store name) filtered on the Tattle id and labelled by hand; never an unnamed store group.
- [ ] `business_date` filtered on every query; it is the experience date (submission counts use `created_at_local`).
- [ ] The rating quoted is named: all-row `avg_rating` is complaint intake; satisfaction = experience surveys only (from 2025-11-12).
- [ ] Incidents counted with `has_incident`, not `rating <= 3`; open = `incident_status = 'open'`; replied = `incident_messaged`; "recovered" is not "replied".
- [ ] Rates computed after summing, never averaged across store rows.
- [ ] One email hashed in the query, never a pasted list; lists go in a `scratch` table.
- [ ] All datasets read-only; intermediate results only in `marketing-data-442316.scratch`.
- [ ] SQL follows the steward layout in `sales-ops-orders/references/sql_style.md`.
