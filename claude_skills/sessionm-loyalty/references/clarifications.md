# Pre-query clarification protocol

> Part of the `sessionm-loyalty` skill. **Read this before running any loyalty query** whose scope the question leaves open.

Settle these before running a loyalty query. Don't ask about items already fixed by the question.

1. **Individual or catering?** These are separate programs with separate expiration rules and wildly different sizes (1.77M vs 96k members, 2026-12-04). If the question doesn't say, ask, or report both split by `member_program` / `point_account_name` and say so.
2. **Current or ever, for catering membership?** `is_catering_member` = in the tier today (96,442); `was_ever_catering_member` = ever (96,461), both on the 2026-12-04 build. For "how many catering customers do we have" the answer is current. Say which you used.
3. **Date range.** Never assume. For balances, "current" means as-of-now (the views read the live account record).
4. **Offers: which kind?** If someone asks for "redemption rate," ask whether they mean reward-store purchases, promotional offers, or both split out. Never return a blended number.
5. **"Points expiring" — by when?** Anchor the window explicitly. Also state whether you're including `is_past_due_not_yet_swept` rows.
6. **"Members" — which population?** All registered (`loyalty_user`), those with a balance, or those with recent activity? These differ by hundreds of thousands.
