#requires -Version 7.2
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Workspace,[switch]$EnableHeldShareFalsification)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if(!$EnableHeldShareFalsification -or !$IsWindows -or ![Environment]::Is64BitProcess -or
    $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or
    $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or !$env:RUNNER_TEMP -or
    $MyInvocation.InvocationName -eq '.'){throw 'core01_share_explicit_hosted_only'}
if(Get-ChildItem Env:|Where-Object Name -like 'DTD_*'){throw 'core01_share_inherited_diagnostic'}
$retainedTemp=Get-Item -LiteralPath $env:RUNNER_TEMP -Force -ErrorAction Stop
if($retainedTemp -isnot [IO.DirectoryInfo] -or (($retainedTemp.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)){
    throw 'core01_share_temp_boundary'
}
$boundary=$retainedTemp.FullName.TrimEnd('\')
$temp=$boundary+'\'
$w=(Resolve-Path -LiteralPath $Workspace).Path
if(!$w.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase)){throw 'core01_share_build_scope'}
$from=Join-Path $w 'source/out/ci/build/Release'
$released=Get-Item -LiteralPath $from
for($p=$released;;$p=$p.Parent){
    if($p -isnot [IO.DirectoryInfo] -or (($p.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)){
        throw 'core01_share_release_chain'
    }
    $current=$p.FullName.TrimEnd('\')
    if($current.Equals($boundary,[StringComparison]::OrdinalIgnoreCase)){break}
    if(!$current.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase) -or $null -eq $p.Parent){
        throw 'core01_share_release_chain'
    }
}
if(Get-ChildItem -LiteralPath $from -Recurse -Force|Where-Object {$_.Attributes -band [IO.FileAttributes]::ReparsePoint}|Select-Object -First 1){
    throw 'core01_share_release_payload'
}
$original=Join-Path $from 'MikuDanceStudio.exe'
$sha=(Get-FileHash -LiteralPath $original -Algorithm SHA256).Hash.ToLowerInvariant()
# Isolate positive Add-Type definitions in a separate PowerShell process as well as separate editor children.
$pwsh=Join-Path $PSHOME 'pwsh.exe'
$posScript=Join-Path $PSScriptRoot 'Run-OwnedCore01NativeDrawReopen-WithLocalProof.ps1'
$PSNativeCommandUseErrorActionPreference=$false
$positiveOutput=@(& $pwsh -NoLogo -NoProfile -NonInteractive -File $posScript -Workspace $w -EnableHeldNativeDrawReopen -PassThruHeldNativeProof)
$positiveExit=$LASTEXITCODE
$PSNativeCommandUseErrorActionPreference=$true
$sentinel='CORE01_LOCAL_TYPED_POSITIVE:'
$proofLines=@($positiveOutput|Where-Object {$_ -is [string] -and $_.StartsWith($sentinel,[StringComparison]::Ordinal)})
$verified=@($positiveOutput|Where-Object {$_ -is [string] -and $_ -ceq '{"status":"core01_owned_native_autopair_and_draw_reopen_verified"}'})
if($positiveExit -ne 0 -or $proofLines.Count -ne 1 -or $verified.Count -ne 1 -or $proofLines[0].Length -gt 4096){
    throw 'core01_share_independent_same_pe_positive_absent'
}
$positive=$proofLines[0].Substring($sentinel.Length)|ConvertFrom-Json -ErrorAction Stop
if($positive.kind -cne 'core01-owned-normal-autosave-reopen-native-draw-v1' -or
    $positive.exeSha256 -cne $sha){throw 'core01_share_independent_same_pe_positive_pe'}
Write-Host '{"status":"core01_owned_native_autopair_and_draw_reopen_verified","independent_positive_before_share":true}'
$root=Join-Path $temp ('core01-emm-lock-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $root
try{
    foreach($n in 'app','model','effect','seed','proof','unlocked','locked','tools'){
        $null=New-Item -ItemType Directory -Path (Join-Path $root $n)
    }
    foreach($member in (Get-ChildItem -LiteralPath $from -Force)){
        Copy-Item -LiteralPath $member.FullName -Destination (Join-Path $root 'app') -Recurse
    }
    $exe=Join-Path $root 'app/MikuDanceStudio.exe'
    if((Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash.ToLowerInvariant() -cne $sha){throw 'core01_share_same_pe_copy'}
    $fixture=Join-Path $root 'authored'
    $null=& python (Join-Path $PSScriptRoot 'make_owned_uv_colors.py') --output $fixture
    Move-Item -LiteralPath (Join-Path $fixture 'UvColorProbe.pmx') -Destination (Join-Path $root 'model/UvColorProbe.pmx')
    Move-Item -LiteralPath (Join-Path $fixture 'UvColorProbe.fx') -Destination (Join-Path $root 'effect/UvColorProbe.fx')
    $proofFile=Join-Path $root 'proof/native-reopen-draw-proof.json'
    $stream=[IO.File]::Open($proofFile,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try{
        $b=[Text.Encoding]::UTF8.GetBytes(($positive|ConvertTo-Json -Depth 5 -Compress))
        $stream.Write($b,0,$b.Length)
    }finally{$stream.Dispose()}
    $package=Join-Path $PSScriptRoot 'core01-emm-share'
    foreach($n in 'Invoke-Core01EmmShare-Held.ps1','OwnedCore01EmmShare-Held.ps1','core01-share-picker.ps1','share_receipt.py'){
        Copy-Item -LiteralPath (Join-Path $package $n) -Destination (Join-Path $root 'tools')
    }
    $nativeDraw=Join-Path $PSScriptRoot 'core01-native-draw'
    foreach($n in 'DtdCpuWindow.owned-vmd.cs','DtdMultiVmdUi.Frame41.cs','DtdPublicWindow.multi.cs','UvColorNative.cs','dtd-core01-owned-save-route.ps1'){
        Copy-Item -LiteralPath (Join-Path $nativeDraw $n) -Destination (Join-Path $root 'tools')
    }
    $env:DTD_CORE01_HELD_EMM_SHARE='approved_after_native_positive'
    & (Join-Path $root 'tools/Invoke-Core01EmmShare-Held.ps1') -OwnedRoot $root -Exe $exe -SameExeSha $sha
}finally{
    [Environment]::SetEnvironmentVariable('DTD_CORE01_HELD_EMM_SHARE',$null,'Process')
    Remove-Item -LiteralPath $root -Force -Recurse -ErrorAction SilentlyContinue
}
