# The two-file lineage and the THREE artifact stores

> Part of the `cowork-artifact-deploy` skill. **Read it when:** on every artifact change, before touching any artifact tool.

## Two files that must move together

Artifacts in scope: `item-sales-builder`, `journey-to-2-4dx`, `discount-intelligence`,
and anything else under `artifacts/` in this repo.

| File | Path | Distinguishing marks |
|---|---|---|
| **Template** (committed) | `artifacts/<id>.html` | `const TOOL='__BQ_TOOL__'`; **no** meta block |
| **Deploy lineage** (shipped) | `scripts/tmp/<id>.deploy.html` | resolved `const TOOL='mcp__<uuid>__execute_sql_readonly'`; meta block at line 1 |

The deploy file is the template plus exactly two additions, nothing else. For
`item-sales-builder` as of 2026-09-11 that is 36,346 → 37,038 bytes, and the `const TOOL`
line moves 185 → 193: an 8-line meta block plus a longer resolved tool id. If your delta
looks different, something else changed — go to the deployed-vs-repo diff (§2).

## §0. THREE artifact stores — never cross them

1. **Cowork desktop artifacts.** `item-sales-builder` et al. Live in the desktop app's
   internal storage, **not** as a file on disk. Written only by `update_artifact` /
   `create_artifact` / `list_artifacts` in a **Cowork** session.
2. **Chat artifacts.** A desktop **Chat** session has artifact tools too, but they write
   to a different store. A Chat session cannot update a Cowork artifact — it will happily
   create a near-identical copy instead (see the preflight notes).
3. **claude.ai Artifacts.** The top-level `Artifact` tool, reachable from cloud sessions.
   A separate store again, with its own `claude.ai/code/artifact/<uuid>` URLs.

**No session can write across these boundaries.** Having artifact tools is not the same as
being able to reach *this* artifact — always confirm the tool can see the target id before
trusting it, and treat a successful "create" as a red flag when you asked for an update.

`Artifact action=list` does **not** return `item-sales-builder`. If the Cowork tools are
missing, **do not** "solve" it by publishing the HTML through the `Artifact` tool. That
creates a duplicate at a new URL, leaves the real artifact stale, and splits the lineage
permanently. A blocked redeploy is a handoff (§6), never a substitute tool.

Being able to create an artifact is not being able to update *that* artifact. Delete any
chat-store duplicate as soon as it appears — a stale copy that looks correct is worse than
no copy.
