---
name: cowork-artifact-deploy
description: How to change and redeploy a Cowork artifact (item-sales-builder, journey-to-2-4dx, discount-intelligence) — the two-file deployed/template lineage, the deployed-vs-repo diff that catches drift, which sessions can actually write artifacts, and the BigQuery connector re-grant that every update clears. Use whenever an artifact's HTML, SQL, meta block or description changes, when an artifact "loads but can't query", or when a redeploy comes back blocked.
---

# Deploying a Cowork artifact

> **Freshness check:** this file must come from a clone of
> `https://github.com/bchristensen-cz/cz_marketing_kb` `main` pulled **this session**.
> If you're reading it from an installed skill package, a fork, or any saved copy, stop
> and re-clone first — it may be stale.

Change and redeploy a Cowork artifact (`item-sales-builder`, `journey-to-2-4dx`, `discount-intelligence`, anything under `artifacts/`). Every artifact is two files that move together: the committed template `artifacts/<id>.html` and the shipped deploy lineage `scripts/tmp/<id>.deploy.html`.

## Steps
0. **Never cross the three artifact stores** (Cowork, Chat, claude.ai). Read [`references/artifact_stores.md`](references/artifact_stores.md) on every artifact change, before touching any artifact tool.
1. **Preflight:** check that `update_artifact` is present before any work. Read [`references/preflight.md`](references/preflight.md) at the start, and especially when the tool is missing (no setting fixes it; Chat mode is not the workaround). If absent, plan the §6 handoff and still do steps 2–3.
2. **Diff deployed vs repo before changing anything.** Only the meta block and the resolved tool id may differ; review the meta `description` with the body. Read [`references/diff_and_edit.md`](references/diff_and_edit.md) before diffing; staging command in [`assets/deploy_commands.md`](assets/deploy_commands.md).
3. **Apply identical edits to both files**, building the deploy file from the currently deployed HTML. Use the regenerate, round-trip and sanity-check snippets in [`assets/deploy_commands.md`](assets/deploy_commands.md); encoding rules in [`references/diff_and_edit.md`](references/diff_and_edit.md).
4. **Deploy, then commit:** hand the deploy-lineage file to `update_artifact` as-is; commit the template with the same edits, same pass.
5. **Re-grant the BigQuery connector, every time.** An update clears the grants; say so in the same message as the redeploy. "Loads but returns nothing" is this, not a SQL bug (detail in [`references/diff_and_edit.md`](references/diff_and_edit.md)).
6. **Blocked session:** when `update_artifact` is absent, read [`references/blocked_handoff.md`](references/blocked_handoff.md) and hand Brent the one-liner; never substitute the claude.ai `Artifact` tool.
7. **Verify without a browser:** `node --check` each extracted `<script>` block and dry-run the emitted SQL (snippet in [`assets/deploy_commands.md`](assets/deploy_commands.md)). Cross-check every hard-coded metric definition against [`sales-ops-orders`](../sales-ops-orders/SKILL.md); derive, don't restate (`is_catering` has drifted three times).

## Checklist
- [ ] §0 no cross-store write: target id confirmed visible to the tool; a "create" when you asked for an update is a red flag; no claude.ai `Artifact` publish of a Cowork artifact; any chat-store duplicate deleted
- [ ] §1 preflight — `update_artifact` present, or handoff planned
- [ ] §2 deployed-vs-repo diff clean (only meta block + resolved tool id)
- [ ] meta `description` reviewed alongside the body
- [ ] §3 both files edited identically; no `__BQ_TOOL__` in the deploy file; exactly one meta block
- [ ] §3 encoding — rebuilt file has the **same non-ASCII byte count**, no BOM (never `Set-Content -Encoding UTF8`)
- [ ] §3 a repo-only fix is drift: redeployed in the same pass or logged as pending in the CLAUDE.md backlog
- [ ] §7 `node --check` clean; emitted SQL dry-runs
- [ ] deployed **and** template committed in the same pass
- [ ] §5 connector re-grant stated in the same message
