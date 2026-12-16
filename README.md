# Cafe Zupas Marketing Knowledge Base

Shared repository of data dictionaries, skills, and SQL for interfacing with Cafe Zupas data via Claude. The goal: **the same question always gets the same answer**, no matter who asks.

## How to use with Claude — session protocol (required)

This KB is **pull-based**: every Claude session works from a fresh copy of `main`, pulled at the start of that session. No installed skill packages, no forks, no saved local copies.

**Two supported ways to pull, depending on the surface.** Cowork sessions have a shell and clone the repo (verified 2026-07-29: a clean shallow clone succeeds in the stock Cowork sandbox with no extra MCP servers). Regular chat has no shell and fetches the raw files from GitHub instead — same freshness, different pipe (verified 2026-08-04 in desktop regular chat and claude.ai in the browser, including a standard-permission user: full files fetched, hash stated, clarifications asked, SQL shown). Mobile is not yet verified. If neither the clone nor the fetch succeeds, rule 5 below fires and no data question can be answered. That's intended: see `CLIENT_SETUP.md`.

1. **Fresh pull, every session** (the repo is public; either path takes seconds):
   - With a shell (Cowork):
     ```
     git clone --depth 1 https://github.com/bchristensen-cz/cz_marketing_kb
     ```
     Clone into the session's temporary working area. If an older copy exists, delete it first.
   - Without a shell (regular chat / browser): fetch the raw files from
     `https://raw.githubusercontent.com/bchristensen-cz/cz_marketing_kb/main/`, starting with `README.md`. **Append a fresh query string to every raw URL** (`README.md?v=<current date and time, e.g. 20261022-1530>`): the fetch tool caches bare URLs for months, and on 2026-10-22 it served a July README with no `decisions/`, `ask-a-data-question` or `guest-feedback` entries, so a session concluded the KB didn't cover Tattle. The query string forces a fresh copy. Fetch each file whole — never work from a summary or a truncated fetch.
2. Read this README, then **`decisions/DECISIONS.md`** (the cross-project decision ledger: what was ruled, when, and where it applies), then **`claude_skills/ask-a-data-question/SKILL.md`**, then the relevant domain skill in `claude_skills/`, then the data dictionaries it references — from the fresh copy only. **Every skill has the same shape (since 2026-12-11): `SKILL.md` is numbered steps plus a final checklist, under 100 lines. Each step links the file it needs and says when to read it: `references/*.md` for rules, definitions and gotchas, `assets/*.sql` for query templates to start from. Read every linked file whose trigger applies, skip the rest, and work through the checklist before delivering.** Reference and asset files never link to each other; they point only to `decisions/` and `data_dictionaries/`. The split keeps every user-facing file small enough to fetch whole from raw GitHub; if a fetch comes back truncated anyway, fetch it again in sections rather than working from the partial copy. `ask-a-data-question` comes first on every question: it resolves fuzzy terms against the data and presents the remaining scope choices as clickable options (plain-text questions where clickable options aren't available), so nobody has to word a question well to get a right answer.
3. **State the KB version** in the first data answer of the session — `git log -1 --format='%h %ad'` with a shell, or fetch `https://github.com/bchristensen-cz/cz_marketing_kb/commit/main.patch?v=<current date and time, e.g. 20261022-1530>` and report the first 7 characters of the sha on the `From <sha>` line plus the `Date:` line — so stale copies are visible. (`api.github.com` is refused by the fetch tool; don't use it.)
4. Users never push, fork, or edit this repo. Findings go to the steward via Asana (see Ground rules).
5. **A failed pull is a hard stop.** If neither the clone nor the raw-file fetch succeeds, say the KB is unavailable and stop — do not answer from general knowledge, do not guess table or column names, and do not query BigQuery. There is deliberately no local fallback: the walls in these skills (approved tables only, canonical definitions, partition filters, the pre-query clarification protocol) exist precisely because unguided querying of this warehouse produces confident wrong answers. Answering without the KB is worse than not answering.

The one-time setup each user needs is in `CLIENT_SETUP.md`: join the shared **Analysis** project (its instructions are deployed centrally by the steward) and add the tiny global backstop. The canonical protocol snippet lives at the bottom of `CLIENT_SETUP.md`.

Provisioning a new person (Claude seat, BigQuery access, Asana, verification, question-wording tips) is the steward's runbook in `ADMIN_ONBOARDING.md`.

Braze-focused projects (e.g. **Braze Canvas Creation**) get their own instruction block from `BRAZE_PROJECT_SETUP.md`: the same pointing-first protocol plus the handful of Braze backstops that stop silent wrong numbers when the Braze MCP connector and dashboard sit next to BigQuery.

Code projects that read BigQuery (the steward's repos in `C:\dev`) get wired to this KB with the prompt in `PROJECT_SETUP.md`: a pointer section for their `CLAUDE.md`, a `-- kb:` commit header on every committed query, and an audit of their existing SQL.

## Structure

```
decisions/            Decision ledger (DECISIONS.md) — one row per ruling that more than one project, tab, mart or skill depends on; read after this README
claude_skills/        Skills — how to query each domain (canonical definitions, joins, gotchas)
  ask-a-data-question/  START HERE — scope any question via clickable choices before querying; references/validation.md bounds every number before it is delivered
  sales-ops-orders/   Order & sales data (order_customer, order_lines, order_sequence); references/ holds cohorts, discounts, recipes, gotchas, … each linked from the SKILL.md step that needs it
  braze-campaigns/    Marketing campaign activity & engagement (braze dataset); references/ holds caveats, holdouts, channel value, …
  sessionm-loyalty/   Loyalty — points, offers, campaign participation (claude.loyalty_*)
  date-dimensions/    Fiscal calendar (4-4-5 periods), week endings, holidays (claude.date_dim)
  paid-media/         Ad spend & reach across Meta, Google Ads, TikTok, Snapchat, Spotify (claude.ad_spend_daily, claude.ad_reach_weekly)
  guest-feedback/     Guest feedback & public reviews from Tattle (claude.guest_feedback*, claude.online_reviews); built for customer service
  cowork-artifact-deploy/  How to change & redeploy an artifact (two-file lineage, drift diff, connector re-grant)
  menu-drift-check/   Steward routine: weekly detector for item renames, new ids, category/item_type moves, price and line-type shifts (sql/checks/menu_drift_weekly.sql)
data_dictionaries/    Column-level documentation per table (braze_data_dictionary.md is an index; per-channel column files live in data_dictionaries/braze/)
sql/                  Build scripts for data marts + validated query templates
artifacts/            Click-to-answer HTML report builders (Cowork artifacts)
```

## Ground rules

1. Only query tables documented here. Upstream raw datasets (`brink.*`, `pulse.*`, `sessionM.*`) contain voids, duplicates, and traps — the marts exist so nobody has to relearn them.
2. Always filter on the partition column — these tables are large. It's **`business_date` on all three** of `order_customer`, `order_sequence` and `order_lines` (the `order_lines` rename landed 2026-07-30).
3. Use the canonical metric definitions in the skills. Don't invent alternate logic.
4. Write ALL SQL in the steward's format (see `claude_skills/sales-ops-orders/references/sql_style.md`): fully qualified table names with backticks around the project only (`` `marketing-data-442316`.sales_ops.order_customer oc ``) **and a table alias on every column reference**, lowercase whenever possible, fixed aliases (`oc` = `order_customer`, `ol` = `order_lines`), leading commas (one space after each) with the **first field flush with `select` (never indented)**, **`from` / `group by` / `order by` values on the keyword line**, **one space before `as` (never alignment-padded, and no padding inside a `case`)**, **a `case` with 2+ `when`s broken across lines with its branches indented one tab**, `where 1=1` + one `and` per line, joins with `on` lined up beneath them and one extra indent per successive join — joins and multi-branch `case` branches are the only indented lines in a query. The steward diagnoses user-generated SQL — it must be instantly readable in his layout.
5. Found a gap or a new gotcha? **Don't edit the repo** — only the data steward (Brent) commits. Log it as an Asana task on the **Claude Data** board (workspace cafezupas.com, project `1216769551099591`), titled `KB finding: <short title>`, with what you observed (including the query) and the proposed change. The steward reviews, merges vetted findings into the repo, and pushes — the next session's clone picks it up automatically.
6. **Never save query results, exports or analysis files into a clone of this repo.** It is a public documentation repo; a stray `.xlsx` or `.csv` committed here is customer or sales data on the open internet. Outputs go to a separate, never-committed folder (the steward's is `C:\dev\cz_outputs`). `.gitignore` blocks the common data file types as a backstop, not as the rule.

## Approved tables

> **Which dataset do you query?** Business questions run on the **`claude` dataset for everyone except the steward**, use `claude.order_customer` and `claude.order_lines` (views over the `sales_ops` tables below) and read `data_dictionaries/claude.order_customer.md` first: the views restrict history to a rolling 3 years, and fold in the `order_sequence` / `customer_attribute` columns with `coalesce(…, 0)` traps. This is a **role** rule, not an access rule: even if your IAM happens to let a `sales_ops` query succeed, business answers still come from `claude` (routing by access broke same-question-same-answer on 2026-08-04). The `claude` order views also exclude test stores 1111 and 999 in their definitions, so **don't add `store_id not in (1111, 999)` to `claude` queries**, write it only on `sales_ops` tables (steward rule 2026-09-03). The `sales_ops` rows below document the canonical definitions that both sides share.

| Table | Grain | Use for |
|---|---|---|
| `marketing-data-442316.claude.order_customer` | 1 row per order | **Standard users' order table.** Everything below plus sequencing, lifetime metrics, `account_type` |
| `marketing-data-442316.claude_pii.*` | same grain as the `claude` twin | **Grant-only (D-046, 2026-10-27).** `claude_pii.order_customer` and `claude_pii.loyalty_user` are the full objects WITH raw email, phone and name; the `claude` twins are their redactions and carry `mapped_email_hash` / `email_hash` instead. Readable by five principals (CS, CAPI, CDI, tkxel, dashboard scheduler) and the steward; `Access Denied` is the expected answer for everyone else. See `data_dictionaries/claude_pii.md` |
| `marketing-data-442316.claude.order_lines` | 1 row per line element | **Standard users' line table.** Carries `business_date` and `store_state` |
| `marketing-data-442316.claude.order_line_discount_detail` | 1 row per discount / promotion component | **Discount detail.** `discount_type`, `discount_origin`, `discount_amount` (negative), loyalty offer ids, `is_employee_meal_discount`. Ties to `order_customer.total_discount_amount` at order grain on closed days. See `data_dictionaries/claude.order_line_discount_detail.md` |
| `marketing-data-442316.claude.order_payment_tender` | 1 row per order | **Payment tender.** `payment_tender`, `primary_tender`, `tenders` array, `tender_count`. Loaded through yesterday (daily build 14:00 UTC); today has no rows. See `data_dictionaries/claude.order_payment_tender.md` |
| `marketing-data-442316.claude.rev_center_gl` | 1 row per revenue center name | **Revenue center -> GL sales account** (3xxx, from Brink's own mapping; view over `sales_ops.rev_center_gl`, rebuilt daily 14:20 UTC). Join `order_lines.rev_center_name` on the exact string. Try 2 Combo dollars sit on the component accounts, not 3020. See `data_dictionaries/sales_ops.rev_center_gl.md` and `claude_skills/sales-ops-orders/references/finance.md` |
| `marketing-data-442316.claude.doordash_transactions` | 1 row per DoorDash transaction row | **DoorDash commission, fees, error charges, adjustments, net payout** per order, Brink store and (from 2024-09) Brink order (view over `sales_ops.doordash_transactions`, rebuilt daily 14:25 UTC). **Source feed complete only through 2026-05-02** (2026-07-20..28 partial, nothing after 07-29). Partition column `transaction_date`. See `data_dictionaries/sales_ops.doordash_transactions.md` |
| `marketing-data-442316.claude.store_info` | 1 row per store | Store dimension for standard users — city, zip, open date, comp status, lat/long. Carries `market` as an alias of `store_state` |
| `marketing-data-442316.claude.items` | 1 row per Brink `item_id` | **Item dimension for standard users** (view over `sales_ops.items`, 3,260 rows on 2026-12-04, rebuilt daily 13:30 UTC = 06:30 MST / 07:30 MDT). Resolve a name to its real ids with `avg_unit_price_90d` (outside Try 2) beside each, `try2_avg_value_90d` for the in-combo value; `launch_date` (derived: 25% of stores) vs `first_sold_date`; `item_status`; `is_catering_item`; digital menu mapping. The "new item" candidate list and the validation benchmark read it. No partition column |
| `marketing-data-442316.claude.item_price_history` | 1 row per item x store x price channel x price | **Item price history from sales** (view over `sales_ops.item_price_history`, 271,335 rows, rebuilt Mondays 14:00 UTC = 07:00 MST / 08:00 MDT). Price actually rung, with `effective_from` / `effective_to`; new price when one price holds >= 70% of a week's lines (>= 5 lines). `is_active` = today's price list. Use it instead of `brinkItems` / `price`, which lag. No partition column |
| `marketing-data-442316.claude.try2_component_price` | 1 row per week x item x price channel | **What a Try 2 entrée is worth inside the combo** (view over `sales_ops.try2_component_price`, 50,452 rows from 2023-01-08, chain-wide, rebuilt Mondays with `item_price_history`). Brink rings components at $0, so this is the allocated value (average + p10 / median / p90) beside the same item's standalone price and the week's `combo_price`. An allocation, not a rung price. No partition column |
| `marketing-data-442316.claude.item_daily` | 1 row per `item_id` x `business_date` | **Item trend and benchmark table** (view over `sales_ops.item_daily`, rolling 3 years). Units, orders, gross, catering slice, combo and modifier line counts per item per day. Partition column is `business_date`. Stores 1111/999 and discount/promotion/surcharge lines already excluded; a week reads in a few MB |
| `marketing-data-442316.claude.date_dim` | 1 row per calendar date | Date dimension, fiscal calendar (4-4-5 periods), week beginning/ending, holidays, continuous period/week counters. Use the `date-dimensions` skill; its `week_ending` is the **Sunday**, which is the CZ week ending (D-015) |
| `marketing-data-442316.sales_ops.order_customer` | 1 row per order | Sales, orders, channels, customers, loyalty |
| `marketing-data-442316.sales_ops.order_lines` | 1 row per line element | Menu mix, items, modifiers, combos |
| `marketing-data-442316.sales_ops.order_sequence` | 1 row per identified-person order | Order sequencing, first-time vs repeat, recency, lifetime counts |
| `marketing-data-442316.sales_ops.store_info` | 1 row per store | Store attributes (name, state, timezone). **"Market" = `store_state`** — there is no market/region/DMA column |
| `marketing-data-442316.braze.*` (69 tables) | 1 row per message event | Campaign activity & engagement — use the `braze-campaigns` skill's templates, don't hand-roll unions |
| `marketing-data-442316.claude.loyalty_user` | 1 row per loyalty member | Loyalty identity (`user_id`, `sm_external_user_id`, `email_hash`, `email_domain`; no address or name since 2026-10-27), program (catering vs individual), tiers |
| `marketing-data-442316.claude.loyalty_points_balance` | 1 row per member per point account | Current points balance, outstanding liability |
| `marketing-data-442316.claude.loyalty_points_expiring` | 1 row per member per expiry date | Points about to expire, expiration forecasting |
| `marketing-data-442316.claude.loyalty_points_activity` | 1 row per point transaction | Points issued / redeemed / expired over time |
| `marketing-data-442316.claude.loyalty_offer_usage` | 1 row per offer issued to a member | Offer & reward redemption rates |
| `marketing-data-442316.claude.loyalty_campaign_participation` | 1 row per campaign event | Loyalty campaign participation, achievements — **always filter `create_date`** |
| `marketing-data-442316.claude.ad_spend_daily` | 1 row per platform / campaign / ad group / ad / day | **Paid media.** Spend, impressions, clicks, conversions, CPM/CTR/CPA/ROAS across Meta, Google Ads, TikTok, Snapchat, Spotify. **Google Ads and Snapchat have no rows after 2026-09-15** (feed gap, measured 2026-12-04). Partition column is `business_date`. Use the `paid-media` skill, 2024 has large coverage gaps and TikTok conversions restate for a week |
| `marketing-data-442316.claude.ad_reach_weekly` | 1 row per platform / campaign / reach level / week | Weekly reach (facebook, snapchat, tiktok only). Partition column is `reach_week`. **Reach is never summed** — see the dictionary |
| `marketing-data-442316.claude.guest_feedback` | 1 row per Tattle survey | **Guest feedback.** Contact-form requests and post-order experience surveys: store, form, `request_type`, rating, comment, incident / reply status, `brink_order_id`, hashed email and phone for guest lookup. Use the `guest-feedback` skill; `avg_rating` is complaint intake, not satisfaction |
| `marketing-data-442316.claude.guest_feedback_snapshots` | 1 row per survey x category | Food Quality / Accuracy / Speed / Hospitality / Online Ordering ratings, comments and reasons (experience surveys, from 2025-11-12) |
| `marketing-data-442316.claude.guest_feedback_answers` | 1 row per survey x question | Every non-PII answer on a survey |
| `marketing-data-442316.claude.guest_feedback_daily` | 1 row per store x day | Survey volume, experience rating, incident and reply funnel by store and week |
| `marketing-data-442316.claude.online_reviews` | 1 row per public review | Google / Yelp / Grubhub / Bing / Apple reviews with the store's public reply |

Loyalty questions use the `sessionm-loyalty` skill; paid-media questions use the `paid-media`
skill. Partition columns by domain: `business_date` (order_customer, order_sequence, order_lines,
item_daily, order_line_discount_detail, order_payment_tender, ad_spend_daily), `create_date` (loyalty_campaign_participation), `reach_week` (ad_reach_weekly), `transaction_date` (doordash_transactions),
and `activity_date` for filtering loyalty_points_activity.

More marts are being added in the `claude` dataset — documented here as they land.
