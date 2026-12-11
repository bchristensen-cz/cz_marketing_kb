---
name: ask-a-data-question
description: Turn a vague or under-specified business question into a fully-scoped one BEFORE querying, by presenting the open choices as clickable options instead of asking the user to write a better question. Use at the START of any sales, order, item, customer, loyalty, or campaign question — especially short ones like "sales by market for these items" that look complete but aren't. Pairs with sales-ops-orders, sessionm-loyalty, and braze-campaigns.
---

# Ask a data question

> **Freshness check:** this file must come from a clone of `https://github.com/bchristensen-cz/cz_marketing_kb` `main` pulled **this session**. If you're reading it from an installed skill package, a fork, or any saved copy, stop and re-clone first — it may be stale.

Read first on every data question. **Never make the user rewrite the question.** Resolve what you
can from the data, present what's left as clickable choices with their consequences shown, the
user picks, then you query. Order: **resolve → ask once → query → validate → answer**.

## Steps
1. **Resolve the nouns against the data before asking anything.** Read
   [`references/term_resolution.md`](references/term_resolution.md) on every question: bounded
   discovery, the noun lookup table, and the ruled meanings of size, market, delivery, tender,
   earned and app user. A user question that "looks complete" is the classic trap; see
   [`references/worked_example.md`](references/worked_example.md) the first time in a session.
2. **Ask once, with clickable options** (`AskUserQuestion`). Read
   [`references/scope_forks.md`](references/scope_forks.md) whenever a fork is left, and on
   every item question: the standard fork set, filter vs breakout, units by default, Try 2 Combo
   eligibility, and the discount/promotion lookalike filter.
3. **Open the domain references the settled scope needs, before writing SQL.** The domain skills
   are [`sales-ops-orders`](../sales-ops-orders/SKILL.md), [`sessionm-loyalty`](../sessionm-loyalty/SKILL.md),
   [`braze-campaigns`](../braze-campaigns/SKILL.md) and [`date-dimensions`](../date-dimensions/SKILL.md).
   Read [`references/domain_routing.md`](references/domain_routing.md) once the forks are settled
   to see which of their reference files apply. When in doubt, read the file.
4. **Query.** SQL follows the steward layout in
   [`../sales-ops-orders/references/sql_style.md`](../sales-ops-orders/references/sql_style.md);
   default to the `claude.*` views.
5. **Validate before delivering.** Read [`references/validation.md`](references/validation.md)
   every time a query has returned the number you are about to deliver: containment (hard stop),
   p90 benchmark, scope echo, then the diagnostic ladder before any qualification question.
6. **Answer with the scope visible.** One line near the top states: the dataset (`claude` or
   `sales_ops`) and the KB commit hash; the resolved meaning of any fuzzy term ("market =
   store_state"); the date range as explicit dates; the choices the user made (catering, combos,
   item list); the locked rules applied (store 1111 excluded, gross not net). Then the validation
   line, then the number, then the SQL. Check [`references/anti_patterns.md`](references/anti_patterns.md)
   before sending.
7. **Report builder on request only.** When the user asks for a report builder, dashboard,
   reusable report or "something I can run myself", read
   [`references/builder_install.md`](references/builder_install.md).

## Checklist
- [ ] Cheap, **bounded** discovery ran first (30–90 day window); resolved items switched to `item_id in (…)`, never a carried-over `regexp_contains(item_name)`.
- [ ] "When did this item launch?" treated as a full-history question, run once on `min(business_date)` for a resolved `item_id`; absent from the recent window means ask before scanning history.
- [ ] No question the data can answer; no dead question (e.g. Try 2 Combo on bowls). Catering is resolved against `order_customer`, not `order_lines` (store 50 disagreement).
- [ ] Size lives in `item_size`, never in `item_name` (D-013); discovery groups by `item_id` and `item_size` with avg unit price; size forked only when the item has more than one size. `item_size is null` is dead.
- [ ] Market = `store_state` (D-008), said in the answer; the blank-state store is excluded or labelled, never a nameless row.
- [ ] Delivery = `oc.destination = 'CZ Delivery'` (D-010); marketplaces (`Third_Party`) and catering delivery are separate forks.
- [ ] Tender = `claude.order_payment_tender.payment_tender` (D-011); range ends yesterday; tender amounts are gross tendered, dollars by tender come from `oc.net_sales`; tender is not channel.
- [ ] Earned = `discount_type in ('Reward Redemption', 'In-cart Points Redemption')` (D-012); never narrowed by `offer_kind`; no fork, except `points_purchase` for points-cost questions.
- [ ] App user = canonical D-020 definition (trailing-12-month non-catering app purchase or scan); no fork on meaning; as-of date and customers-vs-channel resolved; "app-primary" is labelled non-canonical.
- [ ] Fuzzy dates resolved to explicit dates; week ending = Sunday (D-015); fiscal periods via `date-dimensions`.
- [ ] One message, all forks; recommended default first and marked `(Recommended)`; every option label carries its measured consequence.
- [ ] Locked rules (store 1111/999, `net_sales` definition, `person` filter) applied and stated, never offered as forks; forks the user already settled are skipped.
- [ ] A filter and a breakout are never one control; the third same-verb request widens the axis.
- [ ] Item questions answer in **units by default** (D-009); dollars are opt-in `item_gross_sales` with the combo-allocation and gross-not-net warning; no "average item price" without the combo mix; menu price comes from `claude.item_price_history`.
- [ ] Try 2 Combo fork only for soups, sandwiches, salads; mixed-item questions apply it only to eligible items and say which. A zero found under a filter is not a zero.
- [ ] Discount and promotion lines excluded null-safely on all three markers (`item_type`, `rev_center_name`, `line_item_type`); `item_type` shown in candidate lists.
- [ ] Domain references for the settled scope were opened before SQL was written.
- [ ] Every delivered number passed Step 4 validation (D-045) and the validation line is stated next to it.
- [ ] Never guess and caveat; never ask more than once unless an answer opens a new fork; never offer an unmeasured fork.
- [ ] Never return $0 or an empty table as an answer: say what is wrong (name, window, `claude` floor 2023-01-01) and widen.
- [ ] Cohort / first-order questions read `customer_order_count`, `days_since_prev_order`, `first_order_date`, `lifetime_order_count`; never a history scan.
- [ ] User-pasted SQL is checked before running; raw datasets (`pulse.*`, `sessionM.*`, `staging.*`, `brink.*`, `braze_stream.*`, `OrderCustomer`) are a wall violation: say why and offer the mart translation.
- [ ] Chat answers match the report builder (same `week_ending`, same discount filters); the builder is installed only when asked, with this session's own BigQuery tool name.
- [ ] **When done:** anything new learned (a term, a fork that mattered, a bad name resolution) goes to an Asana task `KB finding: <short title>` on the **Claude Data** board (workspace cafezupas.com, project `1216769551099591`), never an edit to this skill or a local copy.
