# §1. Preflight — can this session write artifacts at all?

> Part of the `cowork-artifact-deploy` skill. **Read it when:** at the start of every artifact change, and whenever `update_artifact` is missing.

Check for `update_artifact` **before** doing any work. If it isn't there, `RefreshMcpTools`
will not conjure it (verified 2026-09-09, 09-10, 09-11) and neither will any permission:
no folder grant, connector grant, or admin setting exposes these tools. Don't hunt for a
setting and don't spend turns on it.

Sessions that reach the machine through the remote-devices bridge (85–87 tools: shell,
Filesystem, Desktop Commander, Windows-MCP, Braze, browser) have **not** had the artifact
tools on any attempt since 2026-09-09.

**There is no user-facing control for this.** Verified 2026-09-11 on desktop app
`1.52386.0`: the Cowork new-task screen offers only Chat/Cowork, "Project or folder",
permission mode (Auto) and the model picker. No cloud/local, machine, or execution-location
selector exists. Starting the task fresh from the desktop app produces another bridged
session — tried 2026-09-11, 85 tools, no artifact API. **Do not tell Brent to look for a
setting; there isn't one.** The last confirmed successful `update_artifact` was
**2026-08-21**, so treat this as an app-side change, not a misconfiguration.

**Chat mode is NOT the workaround — tested 2026-09-11, and it makes things worse.** A
Chat session *does* have artifact tools, so the capability is gated on the Chat/Cowork
toggle. But those tools write to the **chat artifact store**, not the Cowork one. Handed
the §6 one-liner, the Chat session read the deploy file, reproduced it byte-for-byte
(SHA256 `9a1a2308…913498`, 37,038 bytes) — and created a **brand-new chat artifact**,
leaving the real Cowork `item-sales-builder` untouched and stale. That is exactly the
duplicate-lineage failure §0 forbids, arrived at from the other direction.

So the two-store rule has a third corner: **Chat artifacts, Cowork artifacts, and
claude.ai Artifacts are three separate stores, and no session can write across them.**

So: if the tools are absent, go straight to §6 and hand off. Do the §2–3 work anyway —
the diff and the two edited files are exactly what the handoff consumes.
