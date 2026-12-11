# §6. Blocked-session handoff

> Part of the `cowork-artifact-deploy` skill. **Read it when:** `update_artifact` is absent from this session.

When `update_artifact` is absent, do everything except the deploy:

1. Run §2 and §3 — reconcile drift, produce both edited files
2. Leave the deploy file at `C:\dev\cz_marketing_kb\scripts\tmp\<id>.deploy.html`
3. Commit the template
4. Hand Brent this one-liner for a session that has the tools:

> Update the Cowork artifact `<id>` in place with the contents of
> `C:\dev\cz_marketing_kb\scripts\tmp\<id>.deploy.html` — use it exactly as-is.
> Don't edit anything.

5. Remind him about §5 (re-grant the BigQuery connector after the update)

Don't re-litigate the missing tool, and don't offer the claude.ai `Artifact` tool as a
substitute (§0). Do not hand this one-liner to a Chat-mode session: it creates a duplicate
in the chat store instead of updating the Cowork artifact (tested 2026-09-11).
