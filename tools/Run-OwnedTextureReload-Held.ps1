param([Parameter(Mandatory)][string]$Workspace,[switch]$EnableHeldTextureReload)
if (!$EnableHeldTextureReload) { throw 'Held reload case: no implicit launch.' }
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') { throw 'Owned hosted Windows only.' }
$w=(Resolve-Path -LiteralPath $Workspace).Path
$exe=Join-Path $w 'source/out/ci/build/Release/MikuDanceStudio.exe'
$caseRoot=Join-Path $env:RUNNER_TEMP ('dtd-tex-scout-'+[guid]::NewGuid().ToString('N'))
$fixture=Join-Path $w 'public-cpu-fixture'
if (Test-Path -LiteralPath $fixture) { throw 'Fresh owned texture fixture directory required.' }
$null=New-Item -ItemType Directory -Path $caseRoot
$locks=[Collections.Generic.List[IO.FileStream]]::new()
$priorMode=[Environment]::GetEnvironmentVariable('DTD_OWNED_TEXTURE_LOOKUP_MODE','Process')
$priorOut=[Environment]::GetEnvironmentVariable('DTD_OWNED_TEXTURE_LOOKUP_OUT','Process')
$priorProvenance=[Environment]::GetEnvironmentVariable('DTD_OWNED_TEXTURE_PROVENANCE','Process')
$priorRoot=[Environment]::GetEnvironmentVariable('DTD_OWNED_TEXTURE_PROVENANCE_ROOT','Process')
$priorReload=[Environment]::GetEnvironmentVariable('DTD_OWNED_TEXTURE_RELOAD_RECEIPT','Process')
function Hold-OwnedBytes($path,[string]$want) {
    $f=Get-Item -LiteralPath $path
    if ($f -isnot [IO.FileInfo] -or $f.LinkType -or $f.Length -lt 1) { throw 'Unexpected file kind.' }
    $fs=[IO.File]::Open($f.FullName,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    $locks.Add($fs)
    $sha=[Security.Cryptography.SHA256]::Create()
    try { $got=[Convert]::ToHexString($sha.ComputeHash($fs)).ToLowerInvariant(); $fs.Position=0 }
    finally { $sha.Dispose() }
    if ($want -and $got -cne $want) { throw 'Owned fixture byte continuity failed.' }
    return $got
}
try {
    $null=& python (Join-Path $PSScriptRoot 'make_owned_texture_lookup.py') $fixture
    $early=Join-Path $fixture 'grid-16384.pmx'
    $late=Join-Path $fixture 'grid-24576.pmx'
    [IO.File]::Move((Join-Path $fixture 'texture-early.pmx'),$early)
    [IO.File]::Move((Join-Path $fixture 'texture-late.pmx'),$late)
    $null=Hold-OwnedBytes $exe ''
    $null=Hold-OwnedBytes $early 'c35f4b1a1a61bde4bc6abc4ce5bc14127c1df7063e9944914e56716f900a6067'
    $null=Hold-OwnedBytes $late 'c779dc075fee59f1ce5fd5127bd97a429cff237fe28ba7d207d9132300c04d2c'
    for ($i=0;$i -lt 48;$i++) {
        $null=Hold-OwnedBytes (Join-Path $fixture ('tex/lookup-prefix-owned-{0:D3}-main.bmp' -f $i)) 'bd161b3340a9eeedb88cb560c7acb514f0fc6d5fa963b865fd0ebc6f90f4381d'
        $null=Hold-OwnedBytes (Join-Path $fixture ('tex/lookup-prefix-owned-{0:D3}-toon.bmp' -f $i)) 'eca13724bff410a270e364aedce6ef5b1622b337f5469f144b2fa241b203ae75'
    }
    $case=Join-Path $caseRoot 'late-owned-shadow'
    $null=New-Item -ItemType Directory -Path $case
    $env:DTD_OWNED_TEXTURE_LOOKUP_MODE='H'
    $env:DTD_OWNED_TEXTURE_PROVENANCE='1'
    $env:DTD_OWNED_TEXTURE_PROVENANCE_ROOT=(Get-Item -LiteralPath $fixture).FullName
    $env:DTD_OWNED_TEXTURE_RELOAD_RECEIPT=Join-Path $case 'reload.json'
    $env:DTD_OWNED_TEXTURE_LOOKUP_OUT=Join-Path $case 'lookup.json'
    & "$PSScriptRoot/Smoke-PublicDTD-H-ReloadHeld.ps1" -EnableHeldTextureReload -Workspace $w -PoseDirectory $case -ResidualScout -PmxCpuOnly -CpuGrid $late -CpuMotion 'owned-texture-scout-no-motion'
    $n=Get-Content -LiteralPath $env:DTD_OWNED_TEXTURE_LOOKUP_OUT -Raw | ConvertFrom-Json
    $u=Get-Content -LiteralPath (Join-Path $case 'texture-ui.json') -Raw | ConvertFrom-Json
    if($n.schema -ne 1 -or $n.mode -cne 'H' -or $n.complete -ne $true -or $n.draws -ne 16 -or $n.warm -ne 4 -or
       $n.errors -ne 0 -or $n.cycles -ne 0 -or $n.pid -ne $u.pid -or $n.tid -ne $u.tid -or
       $u.normal_effects_off -ne $true -or $u.green -lt 120 -or $u.birth -lt 1) {throw 'Shadow scope not observed.'}
    if($n.visits.Count -ne 1 -or $n.visits[0].Count -ne 3 -or $n.visits[0][0] -ne 0 -or
       $n.visits[0][1] -ne 19 -or $n.visits[0][2] -ne 16) {throw 'Expected stock configured fixed route.'}
    if($n.bins.Count -ne 20) {throw 'Unexpected live per-role bins.'}
    for($i=0;$i -lt 20;++$i){
        $row=$n.bins[$i]
        $required=if($i -in 4,19){3840}else{0}
        if($row.Count -ne 5 -or $row[0] -ne [Math]::Floor($i/5.0) -or $row[1] -ne ($i%5) -or
           $row[2] -ne $required -or $row[3] -lt $row[2] -or $row[4] -gt 10000){throw 'Stock live lookup path not matched.'}
    }
    $h=$n.shadow
    if($null -eq $h -or $h.stock_only -ne $true -or $h.callback_conflict -ne 0 -or
       $h.would_hit -lt 1 -or $h.would_hit -gt 7680 -or $h.exact -ne $h.would_hit -or $h.mismatch -ne 0 -or
       $h.not_seeded -lt 0 -or $h.bounded_key_skip -lt 0){throw 'Owned first-slot shadow did not match the stock answers.'}
    @{status='owned_temporary_first_slot_shadow';draws=16;main_live_lookups=3840;toon_live_lookups=3840;
      hypothetical_matches=$h.exact;checked_stock_only=$true;would_hit=$h.would_hit;
      scope='Same owned eligible fixed scene only. No hit supplied to any D3D call, no timing, not proof against other callbacks or product safety.'} |
      ConvertTo-Json -Compress | Write-Host
    $native=$n
    $p=$native.provenance
    $pub=$native.publication
    if ($native.mode -cne 'H' -or $native.warm -ne 4 -or $native.draws -ne 16 -or
        $native.errors -ne 0 -or $native.cycles -ne 0 -or !$native.shadow.stock_only -or
        $native.shadow.would_hit -lt 1 -or $native.shadow.would_hit -ne $native.shadow.exact -or
        $native.shadow.mismatch -ne 0 -or $native.shadow.callback_conflict -ne 0) {
        throw 'Owned publication H structural admission failed.'
    }
    if ($p.windows -ne 16 -or $p.clean -ne 16 -or $p.reasons.Count -ne 5 -or
        $p.writer_begins.Count -ne 5 -or $p.writer_ends.Count -ne 5) {
        throw 'Owned H publication epoch/depth shape was not clean.'
    }
    foreach ($i in 0..4) {
        $before=$p.writer_begins[$i]; $after=$p.writer_ends[$i]
        if ($p.reasons[$i] -ne 0 -or $before -lt 0 -or $before -ne $after) {
            throw 'Owned H publication writer or render provenance did not balance.'
        }
    }
    if ($p.writer_begins[0] -ne 1 -or $p.writer_begins[1] -lt 480 -or
        $p.writer_begins[2] -ne 0 -or $p.writer_begins[3] -ne 0 -or $p.writer_begins[4] -ne 0) {
        throw 'Owned H publication lifetime was not the single initialization without reload/reset.'
    }
    if ($pub.root_configured -ne $true -or $pub.confirm -ne $true -or
        $pub.owned.Count -ne 2 -or $pub.owned[0] -ne 48 -or $pub.owned[1] -ne 48 -or
        $pub.references.Count -ne 2 -or $pub.references[0] -ne 192 -or $pub.references[1] -ne 192 -or
        $pub.duplicate -ne 0 -or $pub.failed -ne 0 -or $pub.malformed -ne 0 -or
        $pub.other_published -lt 0 -or $pub.other_failed -ne 0) {
        throw 'Owned H first-name publication was partial, conflicting, or had a producer error.'
    }
    [ordered]@{status='owned_stock_publication_before_clean_H';own_main=48;own_toon=48;
        matched_references_each=192;other_published=$pub.other_published;clean_draws=16;
        qualification='Positive producer evidence before a clean observed window in the same process; stock only, no in-window mutation, reload, speed, or lock-safety claim.'} |
        ConvertTo-Json -Depth 4 -Compress | Write-Host
} finally {
    [Environment]::SetEnvironmentVariable('DTD_OWNED_TEXTURE_RELOAD_RECEIPT',$priorReload,'Process')
    [Environment]::SetEnvironmentVariable('DTD_OWNED_TEXTURE_PROVENANCE_ROOT',$priorRoot,'Process')
    [Environment]::SetEnvironmentVariable('DTD_OWNED_TEXTURE_PROVENANCE',$priorProvenance,'Process')
    [Environment]::SetEnvironmentVariable('DTD_OWNED_TEXTURE_LOOKUP_OUT',$priorOut,'Process')
    [Environment]::SetEnvironmentVariable('DTD_OWNED_TEXTURE_LOOKUP_MODE',$priorMode,'Process')
    foreach ($l in $locks) { $l.Dispose() }
    if (Test-Path -LiteralPath $caseRoot) { Remove-Item -LiteralPath $caseRoot -Force -Recurse -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $fixture) { Remove-Item -LiteralPath $fixture -Force -Recurse -ErrorAction SilentlyContinue }
}
