# Guest feedback: hard rules in detail

> Part of the `guest-feedback` skill. **Read it when:** on every guest-feedback question, before writing SQL.
> Column docs for all five views are canonical in [`data_dictionaries/claude.guest_feedback.md`](../../../data_dictionaries/claude.guest_feedback.md). The ruling behind the views is D-042 in [`decisions/DECISIONS.md`](../../../decisions/DECISIONS.md).

1. **Never query `tattle.*` directly** for a business question (D-042). The raw tables keep the
   guest's typed name and phone in `_raw`, and six location ids are not Brink ids. The views fix
   the name and phone and remap 110 (= Brink 10). **Not yet remapped (found 2026-12-04):** Tattle
   91 / 92 / 96 / 97 / 99, which look like the 2026 openings Brink 191 San Tan Village / 192
   Ocotillo / 196 Westgate / 197 Rexburg / 199 Tooele (matched on label and city, steward
   confirmation pending). Those rows carry the Tattle id in `store_id` with NULL `store_name` /
   `market` / `is_comp_store` (101 surveys and 308 reviews so far), and `store_id = 199` returns
   nothing. Until the views are redeployed, filter those stores on the Tattle id and label the
   NULL group by hand; never ship an unnamed store group.
2. **Always filter `business_date`.** Every view is partitioned on it underneath. It is the
   **experience date**, not the submission date.
3. **Say which rating you are quoting.** `avg_rating` over everything is a complaint-intake number
   (65% of rows are contact-form complaints). For "how are guests rating us", use
   `avg_experience_rating` from `guest_feedback_daily` or filter
   `feedback_type = 'experience survey'`, and remember those only exist from 2025-11-12.
4. **An incident is opened for a survey rated 1-3, and never for 4-5.** 99.5% of 1-3 ratings carry
   one (30,615 of 30,782, 2026-12-04); 167 do not, so count incidents with `has_incident`, not
   with `rating <= 3`. "Open incidents" = `incident_status = 'open'`. "Did the store reply" =
   `incident_messaged`. "Recovered" is Tattle's outcome and can be set without a reply; do not
   read it as "replied".
5. **Rates are computed after summing** (`countif(...) / count(*)`), never averaged across store
   rows.
6. **Never paste a list of guest emails into SQL.** Hash one address in the query
   (`to_hex(sha256(lower(trim(email))))`). A list belongs in a `scratch` table, not in query text
   that sits in the job log for 180 days.
7. All datasets are read-only. Intermediate results go only to `marketing-data-442316.scratch`.
