# Customer service recipes: notes

> Part of the `guest-feedback` skill. **Read it when:** looking up one guest, or joining feedback to orders or loyalty.

## Everything one guest has told us (`guest_lookup.sql`)

Hash the address in the query; the view holds only the hash. Since 2026-10-27 the same hash
joins to `claude.order_customer.mapped_email_hash` and `claude.loyalty_user.email_hash`, so a
feedback-to-orders or feedback-to-loyalty lookup never needs the address on either side. The
address and the member's name themselves are in `claude_pii.order_customer` /
`claude_pii.loyalty_user`, which only the customer-service grantee and the pipelines can read
([`data_dictionaries/claude_pii.md`](../../../data_dictionaries/claude_pii.md)).

By phone: `gf.phone_hash = to_hex(sha256('1' || regexp_replace(phone, r'\D', '')))` (10 digits,
country code added).

## The order behind a survey (`order_behind_survey.sql`)

18% of surveys carry a `brink_order_id`, from the receipt QR code. The join allows a one-day
`business_date` tolerance either side.

## Recovery funnel (`recovery_funnel_by_week.sql`)

Rates are computed after summing. The template's `avg_experience_rating_unweighted` averages
store-day rows; the weighted experience rating needs the survey view: `avg(rating)` where
`feedback_type = 'experience survey'`.
