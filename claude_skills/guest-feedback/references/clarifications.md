# Pre-query clarifications (guest feedback)

> Part of the `guest-feedback` skill. **Read it when:** before running a query; ask only when the answer changes.

- **Which kind of feedback?** Experience surveys, contact forms, public reviews, or all. A "complaints" question usually means contact forms plus negative experience surveys; a "ratings" question means experience surveys.
- **Date basis.** `business_date` is the experience date; a "this week" count of submissions should use `created_at_local`.
- **Store.** `store_id` / `store_name` / `market` are Brink-based and match `claude.store_info`, except the five unmapped 2026 openings (Tattle 91 / 92 / 96 / 97 / 99, see the hard rules).
