# `claude.date_dim`: what it gives, hard rules, weeks, year-over-year

> Part of the `date-dimensions` skill. **Read it when:** on every date-dimension question, before writing SQL.
> Column-level docs are canonical in [`data_dictionaries/claude.date_dim.md`](../../../data_dictionaries/claude.date_dim.md); this file keeps only the routing and the rules.

`claude.date_dim` is new 2026-08-05: the first date dimension in the interface layer. Before
it, fiscal-calendar questions ("sales by period", "FY26 Q3") were not answerable at all, and
weekly bucketing was hand-rolled per session.

One view, 1 row per calendar date, 2001-01-01 → 2057-10-31, pass-through over the steward's
static `sales_ops.date_dim` table. Project `marketing-data-442316`. Fixed alias: **`dd`**.

## What it gives you (which column for which need)

| Need | Columns |
|---|---|
| Fiscal calendar (**4-4-5**) | `fsc_year`, `fsc_qtr` (3 periods each), `fsc_period` (1–12; P3/6/9/12 are 5-week), `fsc_week`, `fsc_week_of_year`, `fsc_day_of_period`, `fsc_day_of_year` |
| Rolling windows without year-boundary logic | `run_period`, `run_week` — continuous counters, never reset, verified gap-free |
| Mon–Sun week buckets | `week_beginning` (Mon), `week_ending` (Sun — **the** CZ "week ending" since 2026-09-09; equals `last_day(d, week(monday))`) |
| Prior-year week anchors | `week_beginning_ly`, `week_ending_ly` — the same week **364 days** back (day-of-week preserved). New 2026-08-24; see the 53-week caveat under Year-over-year |
| Pretty labels | `day_of_week_full`, `month_full`, `year_month`, `year_quarter` |
| Holiday flags | `holiday` — 25 labels incl. the C5 Thanksgiving span, **populated 2001–2050 only** |
| Mountain-time UTC offset | `mtn_dst`, `mtn_to_utc` (post-2007 rule applied to all years — wrong pre-2007, harmless: order data starts 2018) |

The fiscal year ends on the **last Sunday of December** and begins the Monday after
(FY2026 = 2025-12-29 → 2026-12-27). Most years are 52 weeks; FY2023 and FY2028 are
53-week years and the extra week lands in **period 12**.

## Hard rules

1. **`date_dim` is exempt from the partition-filter rule; the fact table is not.** The
   view is a 4.4 MB unpartitioned dimension — joining it unbounded is fine. The
   `business_date` filter on `order_customer` / `order_lines` is still mandatory.
2. **Resolve fiscal windows to explicit dates *first*, then filter the fact table with
   literals.** BigQuery cannot prune partitions on a filter that arrives through a join
   or subquery. Run a tiny lookup on `date_dim` to get the window's start/end dates,
   then write them into the fact query's `business_date between` — and state them in the
   answer (which the protocol requires anyway).
3. **"Week ending" is the Sunday** — `dd.week_ending` and the `sales-ops-orders` expression
   `last_day(oc.business_date, week(monday))` are the same date (steward rule 2026-09-09, which
   retired the older Saturday label). Business week and fiscal week are one bucket now.
4. **Never approximate fiscal periods with calendar months.** P8 ≠ August (P8 FY2026 =
   2026-07-27 → 2026-08-23). If the user says "period", it comes from `date_dim` or not
   at all.
5. **`holiday is null` is only meaningful through 2050**, and one date carries at most
   one label (collisions resolved silently — Valentine's beats Presidents Day Weekend).

## One week definition (since 2026-09-09, D-015)

Ruling and history: D-015 in [`decisions/DECISIONS.md`](../../../decisions/DECISIONS.md).
The business week and the fiscal week are the same Mon–Sun bucket, labelled by its Sunday.
`last_day(oc.business_date, week(monday))` inline and `dd.week_ending` via a join return the
same date, so pick whichever is cheaper for the query (inline on the fact table when you
don't need other `date_dim` columns). **Every store in every market is closed Sunday, no
exceptions (D-067, 2026-12-09)**: there is no per-market trading calendar, so never infer
closed weekdays from missing sales. Trading is still Mon–Sat — per-trading-day averages
divide by 6 — and the ~4 stray Sunday lines chain-wide sit in the week that contains them.

Before 2026-09-09 a second convention existed: the steward Saturday label,
`date_trunc(oc.business_date, week(sunday)) + 6`, which pushed Sunday rows into the
*following* week. It is retired; older saved SQL that carries it bucketed identically for
Mon–Sat dates and only the label differs (Saturday vs the next day). Snap-to-whole-weeks
and the 364-day YoY rules in `sales-ops-orders` apply unchanged.

## Year-over-year

- **Day-level YoY:** keep the `sales-ops-orders` rule — offset **364 days**
  (`date_sub(d, interval 364 day)`), which preserves day-of-week.
- **Period-level YoY:** same `fsc_period`, `fsc_year - 1`. This is what "P8 vs P8 last
  year" means and is exact even across the 53-week boundary (periods keep their identity;
  only P12 changes length).
- **Week-level YoY (fiscal):** same `fsc_week_of_year`, `fsc_year - 1`. Week 53 (FY2023,
  FY2028) has **no prior-year counterpart** — report it unmatched, don't force a pair. Avoid
  `run_week - 52` across a 53-week boundary.
- **Week-level YoY (calendar / day-of-week aligned):** `week_beginning_ly` /
  `week_ending_ly` are the 364-day offset precomputed, so the LY week anchor is a column
  instead of arithmetic. **They are not a fiscal-week lookup.** In a year following a
  53-week year they land one fiscal week early for the *entire* year — FY2024 and FY2029 are
  off by +1 on all 364 days (2024-06-03 is FY2024 W23; its `week_beginning_ly` 2023-06-05 is
  FY2023 W24). Pick deliberately: `_ly` when the comparison should preserve day-of-week and
  calendar position, `fsc_week_of_year` when it should preserve fiscal week identity. State
  which one the answer used.

## Notes on the templates

- Fiscal window (`fiscal_window.sql`): step 1 resolves the window, step 2 queries the fact
  with those literals, joining `date_dim` only for labels. Confirm the id/measure columns
  against `claude.order_customer.md` as usual — the pattern is the two-step date resolution,
  not the measure list.
- Trailing N complete periods (`trailing_periods.sql`): then run step 2 as above with the
  returned literals. `run_period` / `run_week` exist precisely so this needs no year-boundary
  arithmetic.
- Holiday effect (`holiday_effect.sql`): state in the answer that per-day normalization
  matters (a "weekend" label covers 2 days), and that Sunday-dated labels (Easter, C5 -
  Sunday) are closed days — an empty group there is correct, not missing data.
