# Installing the item-sales builder (Cowork artifact)

> Part of the `ask-a-data-question` skill. Read `../SKILL.md` first; this file is loaded on demand.
> **Read it when:** the user asks for a report builder, a dashboard, a reusable report, or
> "something I can run myself", or a chat answer must match the builder's numbers.

The repo ships a persistent click-to-run report page at
[`artifacts/item-sales-builder.html`](../../../artifacts/item-sales-builder.html) — a general
report builder over `claude.order_lines`, not just an item report (rebuilt 2026-07-30; the
filename and artifact id are kept for continuity so existing pinned pages keep working).

What it covers:

| | |
|---|---|
| **Items** | optional — search resolves names against live data; leave empty for all items |
| **Time grain** | none / week ending (Sunday) / day / month / quarter / year, with snap-to-whole-weeks |
| **Break out by** | any combination, in the order clicked: market, store, item, item category, menu section, menu group, item size, catering, sale shape |
| **Filters** | catering (exclude / include / only) and combo handling (all / alone / in-combo) — **independent of** whether either is broken out |
| **Measures** | units (default), orders, item gross sales, item net sales — multi-select, each with its warning |

Locked rules are applied and listed on the page: stores 1111 and 999 excluded, null-safe
discount exclusions, 10,000-row cap with a truncation warning. The generated SQL is always
shown and copyable, and results export to CSV.

**Its answers must match yours.** If you answer one of these questions in chat, use the
same expressions — particularly `week_ending` and the null-safe discount filters. (Stores
1111/999 are excluded by the `claude` views themselves; neither the tool nor your chat SQL
needs to write the predicate — steward rule 2026-09-03.) A tool and a chat answer that
disagree is worse than either one alone.

**It does not arrive by cloning.** Cloning gives an inert HTML file in a temp folder.
Cowork artifacts live in a per-user manifest, so the page has to be registered inside the
user's own session.

**Install it when the user asks for a report builder, a dashboard, a reusable report, or
"something I can run myself."** Don't install it unprompted.

Steps:

1. Read `artifacts/item-sales-builder.html` from **this session's fresh clone**.
2. Replace the placeholder **`__BQ_TOOL__`** with the *fully-qualified name of the BigQuery
   read-only query tool available in this session* — something shaped like
   `mcp__<connector-id>__execute_sql_readonly`. **Use your own session's tool name; never
   copy one out of documentation or a previous session.**
3. Write the substituted HTML to your working directory and call `create_artifact` with
   `id: "item-sales-builder"` and that same tool name in `mcp_tools`.
4. Tell the user it's pinned and re-openable, and that it re-queries live on each open.

> **Why the placeholder exists.** Connector ids are assigned **per user**. A hardcoded id
> works for exactly one person and fails for everyone else — and it fails *after the page
> renders correctly*, so it looks like a data problem rather than a setup problem. The page
> carries a guard: if `__BQ_TOOL__` was never substituted it disables its own buttons and
> says so, rather than presenting an empty report.

If `create_artifact` isn't available in the session, say so plainly — the user is likely not
in Cowork mode — and fall back to answering the question in chat with this skill's normal
clickable-choices flow. Don't paste raw HTML into the conversation as a substitute.

To change the builder itself, see the `cowork-artifact-deploy` skill.
