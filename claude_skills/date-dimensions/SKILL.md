---
name: date-dimensions
description: How to group and compare Cafe Zupas data over time using claude.date_dim, fiscal years, quarters, periods (4-4-5), fiscal weeks, week endings, holidays, and continuous period/week counters. Use whenever a question says "period", "P8", "fiscal year/quarter", "same period last year", "holiday", or needs weekly/period bucketing beyond plain months. Pairs with sales-ops-orders (trading is Mon–Sat; the reporting week is Mon–Sun, labelled by its Sunday).
---

# Date dimensions and the fiscal calendar (`claude.date_dim`)

> **Freshness check:** this file must come from a clone of `https://github.com/bchristensen-cz/cz_marketing_kb` `main` pulled **this session**. If you're reading it from an installed skill package, a fork, or any saved copy, stop and re-clone first — it may be stale.

Group and compare data by fiscal year / quarter / period (4-4-5), fiscal week, week ending, holiday or rolling period counters. One view, `claude.date_dim` (alias **`dd`**, 1 row per date, 2001-01-01 → 2057-10-31).

## Steps
1. Read [`references/date_dim_rules.md`](references/date_dim_rules.md) on every question: which column answers which need, the hard rules, the one week definition (D-015) and the year-over-year choices. Column detail is in [`data_dictionaries/claude.date_dim.md`](../../data_dictionaries/claude.date_dim.md); read it before a non-trivial query.
2. Resolve the scope forks (calendar vs fiscal quarter/year, holiday day vs span). Read [`references/clarifications.md`](references/clarifications.md) before running any query that buckets by quarter, year, week or holiday.
3. Resolve the fiscal window to explicit dates with a tiny `date_dim` lookup, then filter the fact table with those literals. Start from [`assets/fiscal_window.sql`](assets/fiscal_window.sql) (period by week) or [`assets/trailing_periods.sql`](assets/trailing_periods.sql) (trailing N complete periods).
4. For holiday comparisons start from [`assets/holiday_effect.sql`](assets/holiday_effect.sql) and normalize per day.
5. Pick the YoY basis deliberately (364-day, same period, same fiscal week, or `_ly` columns) and state which one the answer used.
6. Write SQL in the steward layout: read [`../sales-ops-orders/references/sql_style.md`](../sales-ops-orders/references/sql_style.md) before the first SQL of the session.
7. If the question needs closures, dates past 2050 or an unlisted holiday, read [`references/known_gaps.md`](references/known_gaps.md) and log a `KB finding:` task instead of hand-coding dates.

## Checklist
- [ ] `date_dim` joined unbounded is fine; the fact table still has its `business_date` filter.
- [ ] Fiscal window resolved to literal dates first, fact filtered with `business_date between` literals, and the dates stated in the answer.
- [ ] "Week ending" = the Sunday: `dd.week_ending` = `last_day(d, week(monday))` (D-015); no Saturday label.
- [ ] Every store is closed Sunday (D-067); trading is Mon–Sat, per-trading-day averages divide by 6; never infer closed days from missing sales.
- [ ] Fiscal periods never approximated with calendar months (P8 FY2026 = 2026-07-27 → 2026-08-23, not August).
- [ ] `holiday is null` only read through 2050; one label per date at most.
- [ ] Day-level YoY = 364-day offset; period YoY = same `fsc_period`, `fsc_year - 1`; fiscal week 53 (FY2023, FY2028) reported unmatched; no `run_week - 52` across a 53-week boundary.
- [ ] `week_beginning_ly` / `week_ending_ly` used only for day-of-week aligned YoY (off one fiscal week all of FY2024 / FY2029); basis stated.
- [ ] Calendar vs fiscal quarter/year asked when unspecified, with date spans in the options.
- [ ] Holiday answers show which labels were counted; Sunday-dated labels are closed days.
- [ ] SQL follows the steward layout in `sales-ops-orders/references/sql_style.md`; fixed alias `dd`.
- [ ] Gaps and new gotchas logged as `KB finding: <short title>` on the Claude Data Asana board, never edited into the repo.
