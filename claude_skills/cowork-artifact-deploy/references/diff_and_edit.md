# §2, §3, §5, §7: drift, editing, connector re-grant, static verification

> Part of the `cowork-artifact-deploy` skill. **Read it when:** before diffing or editing an artifact, and again after deploying. Shell commands for each step are in the skill's `assets/deploy_commands.md`.

## §2. Diff deployed vs repo BEFORE changing anything

The repo and the deployed artifact drift **both ways**, same as scheduled queries. Never
assume `artifacts/<id>.html` is what's live. Stage the live HTML (`device_stage_files`; this
read works from a bridged session even when the write doesn't) and compare.

Exactly **two** differences are legitimate:

1. an injected `<script type="application/json" id="cowork-artifact-meta">` block near
   the top — `name`, `description`, `mcpTools`, `mcpServerNames`
2. `const TOOL='__BQ_TOOL__'` in the repo, resolved to
   `const TOOL='mcp__<server-uuid>__execute_sql_readonly'` in the deployed copy

**Anything else is real drift and must be reconciled before shipping.** Found 2026-09-09:
the repo had silently dropped the `store_id not in (1111, 999)` predicate that both
`claude` views apply, and reworded the steward-rules sentence — never redeployed. The meta
block's `description` was also still carrying the retired "week ending Saturday" wording.

**The meta block is content.** Its `description` is what users read in the artifact list.
When a definition changes (week-ending rule, catering split, measure names), the meta
`description` needs the same edit as the page body. Reviewing only the `<body>` misses it.

## §3. Apply identical edits to BOTH files

Build the deploy file **from the currently deployed HTML**, not from the repo template —
that preserves the resolved tool id and today's working state. Then apply the same edit to
the template.

> ⚠️ **Never use `Get-Content -Raw` / `Set-Content -Encoding UTF8` on these files.**
> Windows PowerShell 5.1 reads UTF-8 as ANSI and re-encodes on write, silently
> double-encoding every em dash and arrow and prepending a BOM. Verified 2026-09-11:
> that round-trip turned 80 non-ASCII bytes into 201 and grew the file 37,038 → 37,159
> while `Compare-Object` still reported the lines identical — the corruption is invisible
> to a line diff. Use `[IO.File]::ReadAllText/WriteAllText` with an explicit
> `UTF8Encoding($false)`. The repo is LF; `WriteAllText` preserves it.

Round-trip check: rebuilding from an unchanged template must be **byte**-identical to the
live copy (verified 2026-09-11 on `item-sales-builder`: 37,038 bytes, 80 non-ASCII, exact).
Compare bytes, not lines. Before shipping, the deploy file must have **no** `__BQ_TOOL__`
left and **exactly one** meta block.

**Editing the repo copy alone is drift.** A fix to `artifacts/*.html` only counts once
it's redeployed. Fix and redeploy in the same pass, or log it as pending in the CLAUDE.md
backlog — never leave it implicit.

## §4. Deploy, then commit

Hand the **deploy-lineage** file to `update_artifact` as-is. Commit the **template** plus
the same edits. Both, same pass.

## §5. Re-grant the BigQuery connector — every single time

**An update clears the artifact's connector grants.** The page then loads normally and
every query fails. The meta block ships with `"mcpTools": []` / `"mcpServerNames": []`;
re-granting BigQuery in the desktop UI is what repopulates it.

Say this in the **same message** as the redeploy, before the user goes looking. An
artifact that "loads but returns nothing" after a deploy is this, not a SQL bug — check
the grant before debugging the query.

## §7. Verify without a browser

The artifact can't be opened from a bridged session, so verify statically: extract the
`<script>` blocks, `node --check` each one, then run the SQL the generator emits through
BigQuery as a dry run. That catches the two failure modes that actually ship: a syntax error
that blanks the page, and a query that references a dropped column.

Cross-check any metric definition the artifact hard-codes against the `sales-ops-orders`
skill — the artifact is a *consumer* of those definitions and must not invent its own.
`is_catering` in particular has drifted three times; derive, don't restate.
