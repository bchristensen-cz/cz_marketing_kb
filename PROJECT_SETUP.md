# Project setup: wiring a Claude Code project to the KB

For the steward's own projects (a folder in `C:\dev`, usually a repo with Cloud Run code, a dashboard or scripts) that read BigQuery. Paste the prompt below into a Claude Code session opened in that project. It adds a pointer section to the project's `CLAUDE.md`, inventories the project's existing queries, and audits them against the KB without changing query logic until you approve.

The `CLAUDE.md` block points at the KB and never copies definitions out of it: copied rules freeze on the day they were pasted and drift, which is how two projects end up with two answers. Every query committed in a project carries a `-- kb:` header naming the KB commit and skill it follows, so when a rule changes here, `grep -r "kb:"` across `C:\dev` finds every query that depends on it.

If the block below changes, re-run the prompt in each project (step 3 replaces the section in place).

---

## The prompt

````
# Task: wire this project to the Cafe Zupas knowledge base for BigQuery

This project reads Cafe Zupas data from BigQuery (marketing-data-442316).
Every query it runs, and every query you write for it, must follow the
knowledge base (KB) at https://github.com/bchristensen-cz/cz_marketing_kb
so its numbers match everyone else's. Do the steps below in order.

1. Read the KB. Shallow-clone main into your scratchpad (never into this
   project):
     git clone --depth 1 https://github.com/bchristensen-cz/cz_marketing_kb <scratchpad>/cz_marketing_kb
   Read README.md, decisions/DECISIONS.md,
   claude_skills/ask-a-data-question/SKILL.md, then the domain skills and
   data dictionaries for the tables this project touches. Record the
   commit: git log -1 --format='%h %ad'.

2. Inventory this project's BigQuery use. Search the whole project for
   marketing-data-442316, dataset names (claude., sales_ops., braze.,
   brink., pulse., sessionM., staging., temps.), BigQuery client calls,
   .sql files, and SQL embedded in strings. List every query: file:line,
   tables read, and the KB skill / dictionary that governs it.

3. Update CLAUDE.md. Add the block below verbatim as its own section. If
   a section with the same heading already exists, replace it in place.
   If the project has no CLAUDE.md, create one with just this section.
   Leave every other section alone. Do not copy KB content (definitions,
   column lists, SQL) into CLAUDE.md.

4. Audit, don't fix. For every query from step 2, check it against the KB:
   raw datasets used for business logic, sales_ops where the claude
   dataset applies, missing or late partition filter, unbounded scans,
   non-canonical definitions (net sales, catering, store exclusions, week
   ending, item_id vs item_name, person vs account ids, and so on), guessed
   columns, SQL style. Give me a table: file:line, issue, KB rule (file
   path), proposed fix. Change no query logic until I say go.

5. Report: KB commit used, files changed, the audit table, and anything
   this project needs that the KB does not cover. Those are KB gaps: list
   them with a draft "KB finding:" title each; do not invent logic.

--- block for CLAUDE.md (start) ---
## BigQuery data: knowledge base protocol

This project reads Cafe Zupas data from BigQuery (`marketing-data-442316`).
The only approved source for table choice, joins, filters and metric
definitions is the knowledge base (KB):
https://github.com/bchristensen-cz/cz_marketing_kb

Before writing, changing, reviewing or running any query (ad hoc, in code,
in a .sql file, in a dashboard or scheduled job):

1. Fresh copy every session: `git clone --depth 1
   https://github.com/bchristensen-cz/cz_marketing_kb` into the session
   scratchpad, deleting any older copy first. Never clone into this repo,
   and never work from memory, a previous session, or query snippets
   already in this repo (they may predate a KB rule change).
2. Read the KB's README.md, decisions/DECISIONS.md and
   claude_skills/ask-a-data-question/SKILL.md, then the domain skill
   (SKILL.md plus the references/ files its table says apply) and the
   data dictionary of every table the query touches.
3. Use only the README's "Approved tables" and follow its "Which dataset
   do you query?" rule (business logic on the `claude` dataset; `sales_ops`
   only where the KB says so). Raw datasets (brink, pulse, sessionM) are
   never used for business logic. Use the skills' canonical definitions
   verbatim. Never guess a table or column name.
4. Filter on the partition column (`business_date`) early and select only
   the columns needed; no unbounded scans.
5. Write SQL in the KB's style
   (claude_skills/sales-ops-orders/references/sql_style.md).
6. Every query committed to this repo starts with a header comment naming
   the KB commit, the skill / dictionary it follows, and the date, e.g.
   `-- kb: 9403f77 sales-ops-orders, claude.order_customer.md 2026-12-08`.
   Update the header whenever the query is revisited against a newer KB.
7. State the KB commit in the first data answer of a session and always
   show the SQL.
8. If the KB cannot be cloned, stop: no queries, no guessed logic.
9. If the KB does not cover what is needed, or the data contradicts it,
   do not improvise and do not edit the KB from this project. Tell Brent
   and draft a `KB finding: <title>` task for the Claude Data Asana board
   (project 1216769551099591) with the query and what you observed.
10. Query results, exports, screenshots and other data outputs never go in
    this repo. They go to C:\dev\cz_outputs\analysis, \reports or \scratch.
--- block for CLAUDE.md (end) ---
````
