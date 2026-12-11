# Known gaps (guest feedback)

> Part of the `guest-feedback` skill. **Read it when:** a question needs guest identity, item-level feedback, review text, or Tattle's "satisfied" rollup. Log these as `KB finding:` tasks, do not improvise.

- No guest identity beyond the hashes: a feedback-to-customer join goes through `brink_order_id` (18% of surveys) or on `oc.mapped_email_hash = gf.email_hash` (same sha256 recipe on both sides, no address needed; `claude.order_customer` has no `mapped_email`).
- `tattle.menu_level_feedback_daily` (per-item feedback) and `tattle.incident_reward_codes` are empty; item-level feedback is not available yet.
- Public review text is Google and Grubhub only.
- Tattle's "satisfied" rollup does not map to any survey-level timestamp exactly.
- Tattle ids 91 / 92 / 96 / 97 / 99 not yet mapped to Brink 191 / 192 / 196 / 197 / 199 (found 2026-12-04; 101 surveys and 308 reviews carry NULL store).
