# Pre-query clarification protocol (date-dimension additions)

> Part of the `date-dimensions` skill. **Read it when:** before running any query that buckets by quarter, year, week or holiday.

These forks join the standard set in `ask-a-data-question`:

1. **"Quarter" / "year" — calendar or fiscal?** Both are now answerable and they
   disagree near year-end (2025-12-29 → 12-31 is calendar 2025 but FY2026 P1). If the
   user doesn't say, ask, with the date spans in the option labels. "Period" needs no
   fork — it can only mean fiscal.
2. **"Week" is one definition:** Mon–Sun, labelled by its Sunday (`dd.week_ending` =
   `last_day(d, week(monday))`). No fork to ask. Trading is Mon–Sat, so per-trading-day
   averages divide by 6.
3. **"Holiday sales" — the day, or the span?** Memorial Day alone vs its weekend; C5 vs
   Thanksgiving Day. The labels encode this — show the user which labels you counted.
