# Deploy commands (cowork-artifact-deploy)

Copy-and-adapt snippets for §2, §3 and §7. Rules and rationale live in the skill's references.
Never `Get-Content -Raw` / `Set-Content -Encoding UTF8` on artifact files; use
`[IO.File]` with `UTF8Encoding($false)`.

## §2 Stage the live HTML for the deployed-vs-repo diff

```
device_stage_files(artifact_ids=['<id>'])
# → /mnt/user-data/uploads/cowork-artifacts/<id>/index.html
```

(this read works from a bridged session even when the write doesn't)

## §3 Regenerate the deploy-lineage file from the repo template

```powershell
# regenerate the deploy-lineage file from the repo template after editing it
$id   = 'item-sales-builder'
$repo = 'C:\dev\cz_marketing_kb'
$enc  = New-Object System.Text.UTF8Encoding($false)   # UTF-8, no BOM
$livePath = "$repo\scripts\tmp\$id.deploy.html"

# carry forward the meta block + resolved tool id from the live copy
$live = [IO.File]::ReadAllText($livePath, [Text.Encoding]::UTF8)
$meta = [regex]::Match($live, '(?s)^.*?</script>\r?\n').Value
$tool = [regex]::Match($live, "const TOOL='([^']+)'").Groups[1].Value

$tpl  = [IO.File]::ReadAllText("$repo\artifacts\$id.html", [Text.Encoding]::UTF8)
$out  = $meta + (($tpl -replace '(?s)^<!DOCTYPE html>\r?\n?', '') -replace '__BQ_TOOL__', $tool)
[IO.File]::WriteAllText($livePath, $out, $enc)
```

## §3 Round-trip check (compare bytes, not lines)

```powershell
$a=[IO.File]::ReadAllBytes($rebuilt); $b=[IO.File]::ReadAllBytes($livePath)
"non-ascii: $(($a|?{$_ -gt 127}).Count) vs $(($b|?{$_ -gt 127}).Count)"
"identical: $(-not (Compare-Object $a $b))"
```

## §3 Sanity check before shipping (no `__BQ_TOOL__`, exactly one meta block)

```powershell
Select-String "$repo\scripts\tmp\$id.deploy.html" -Pattern '__BQ_TOOL__','cowork-artifact-meta','const TOOL'
```

## §7 Verify without a browser

```powershell
# JS parses?
node --check <extracted script block>
# emitted SQL is valid and cheap?  run it dry-run through BigQuery
```
