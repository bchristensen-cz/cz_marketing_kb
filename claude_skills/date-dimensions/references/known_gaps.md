# Known gaps / not yet answerable (date dimensions)

> Part of the `date-dimensions` skill. **Read it when:** a question needs closures, dates past 2050, or a holiday that is not in the label list.

- **No `is_business_day` / store-closure flag.** Sundays-closed is a convention in the
  skills, not a column; one-off closures (weather, remodels) aren't recorded anywhere.
- **Holiday labels stop at 2050** and the table itself at 2057-10-31 — forward planning
  past those dates silently loses flags/rows.
- **The holiday list is fixed** — no Mother's Day, Super Bowl Sunday, or regional events,
  which arguably matter more for a soup chain than Columbus Day. If a question needs one,
  it's a KB gap: log it, don't hand-code dates in a session.

Found a gap or a new gotcha? **Don't edit the repo** — log it as an Asana task on the
**Claude Data** board titled `KB finding: <short title>` with the query and proposed
change.
