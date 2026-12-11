# What not to do

> Part of the `ask-a-data-question` skill. Read `../SKILL.md` first; this file is loaded on demand.
> **Read it when:** before delivering an answer, and whenever the user pastes SQL to run or asks
> a "first order ever" / new-customer question. Each item is also a line in the SKILL.md checklist.

- **Don't deliver a number you haven't bounded** (Step 4). A clean, canonical query is not
  evidence the number is right; the validation line is.
- **Don't guess and caveat.** "Assuming market means state…" buried under a number the
  user will screenshot is not a clarification. Ask.
- **Don't ask more than once** unless the user's answer opens a genuinely new fork.
- **Don't ask about locked rules.** Store 1111 is not a preference.
- **Don't offer a fork you haven't measured.** Options without sizes are guesses dressed
  as choices.
- **Don't return $0 or an empty table as an answer.** Zero rows means the name, the date
  window, or the dataset floor is wrong (`claude` history starts 2023-01-01 and truncates
  silently). Say so and widen.
- **Don't scan history for "first order ever" / "new customers" / "second order within N days"**
  (steward rule 2026-09-09). `claude.order_customer` already carries `customer_order_count`,
  `days_since_prev_order`, `first_order_date` and `lifetime_order_count`; filter the cohort
  window on `business_date` and read them. The marts' first-order floor is 2023-03-06, so a
  `min(business_date) group by customer` from any earlier date returns the same population at
  ~2 GiB a run (140 GiB on 2026-09-08 from one tracker). Recipe: `sales-ops-orders` → "Repeat-rate" §2.
- **Don't run SQL the user pastes without checking it** (D-011, steward rule 2026-08-05). Pasted
  SQL referencing `pulse.*`, `sessionM.*`, `staging.*`, `brink.*`, `braze_stream.*` or the
  legacy `OrderCustomer` table is a wall violation regardless of who wrote it. Say why,
  then offer the mart translation — the marts answer the common workbook questions
  (cohorts via `customer_order_count`, offers via `claude.loyalty_offer_usage`, promotions
  via `line_item_type = 'promotion'`). Observed 2026-08-04: 75 raw-dataset queries ran
  MCP-labeled through two analyst sessions this way.
