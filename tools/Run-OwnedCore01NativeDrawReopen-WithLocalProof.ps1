#requires -Version 7.2
param([Parameter(Mandatory)][string]$Workspace,[switch]$EnableHeldNativeDrawReopen,[switch]$PassThruHeldNativeProof)
$ErrorActionPreference='Stop';$PSNativeCommandUseErrorActionPreference=$true
if(!$EnableHeldNativeDrawReopen -or !$IsWindows -or ![Environment]::Is64BitProcess -or
    $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or
    $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or !$env:RUNNER_TEMP){throw 'owned_core01_disposable_only'}
$temp=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd('\')+'\'
$w=(Resolve-Path -LiteralPath $Workspace).Path
if(!$w.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase) -or
   ((Get-Item -LiteralPath $w).Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'owned_core01_build_scope'}
if(Get-ChildItem Env: | Where-Object Name -like 'DTD_*'){throw 'owned_core01_existing_diagnostic_scope'}
$from=Join-Path $w 'source/out/ci/build/Release'
$released=Get-Item -LiteralPath $from
if($released -isnot [IO.DirectoryInfo] -or $released.LinkType -or
   (Get-ChildItem -LiteralPath $from -Recurse -Force | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint } | Select-Object -First 1)){
    throw 'owned_core01_build_release_shape'
}
$root=Join-Path $temp ('core01-native-pair-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $root
try {
    foreach($name in @('app','model','effect','project','control','renders','tools')){
        $null=New-Item -ItemType Directory -Path (Join-Path $root $name)
    }
    $app=Join-Path $root 'app'
    foreach($member in (Get-ChildItem -LiteralPath $from -Force)){
        Copy-Item -LiteralPath $member.FullName -Destination $app -Recurse
    }
    $actual=Join-Path $app 'MikuDanceStudio.exe'
    $original=Join-Path $from 'MikuDanceStudio.exe'
    $sha=(Get-FileHash -LiteralPath $original -Algorithm SHA256).Hash.ToLowerInvariant()
    if((Get-FileHash -LiteralPath $actual -Algorithm SHA256).Hash.ToLowerInvariant() -cne $sha){throw 'owned_core01_exact_copied_pe'}
    $fixture=Join-Path $root 'authored'
    $null=& python (Join-Path $PSScriptRoot 'make_owned_uv_colors.py') --output $fixture
    Move-Item -LiteralPath (Join-Path $fixture 'UvColorProbe.pmx') -Destination (Join-Path $root 'model/UvColorProbe.pmx')
    Move-Item -LiteralPath (Join-Path $fixture 'UvColorProbe.fx') -Destination (Join-Path $root 'effect/UvColorProbe.fx')
    $tools=Join-Path $root 'tools'
    $package=Join-Path $PSScriptRoot 'core01-native-draw'
    foreach($file in @('Invoke-Core01NativeDrawReopen-Held.ps1','DtdCpuWindow.owned-vmd.cs','DtdMultiVmdUi.Frame41.cs',
         'DtdPublicWindow.multi.cs','UvColorNative.cs','core01-picker.ps1','core01-native-reducer.py','dtd-core01-owned-save-route.ps1')){
       Copy-Item -LiteralPath (Join-Path $package $file) -Destination $tools
    }
    $env:DTD_CORE01_HELD_NATIVE_DRAW='approved'
    & (Join-Path $tools 'Invoke-Core01NativeDrawReopen-Held.ps1') -OwnedRoot $root -Exe $actual -ExeSha256 $sha
    if(!(Test-Path -LiteralPath (Join-Path $root 'native-reopen-draw-proof.json') -PathType Leaf)){throw 'owned_core01_sealed_proof_missing'}
    if($PassThruHeldNativeProof){
        $proofPath=Join-Path $root 'native-reopen-draw-proof.json'
        $proofFile=Get-Item -LiteralPath $proofPath
        if($proofFile.Length -lt 40 -or $proofFile.Length -gt 4096 -or
           ($proofFile.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'owned_core01_positive_handoff_proof_shape'}
        $proof=Get-Content -LiteralPath $proofPath -Raw|ConvertFrom-Json -ErrorAction Stop
        if($proof.kind -cne 'core01-owned-normal-autosave-reopen-native-draw-v1' -or
           $proof.exeSha256 -cne $sha -or $proof.synthetic -ne $true -or $proof.nativeReopen -ne $true -or
           $proof.exactMapping -ne $true -or $proof.authored_d3d_ok -lt 1 -or $proof.control_default_d3d_ok -lt 1){
            throw 'owned_core01_positive_handoff_proof_mismatch'
        }
        Write-Output ('CORE01_LOCAL_TYPED_POSITIVE:'+($proof|ConvertTo-Json -Depth 5 -Compress))
    }

} finally {
    [Environment]::SetEnvironmentVariable('DTD_CORE01_HELD_NATIVE_DRAW',$null,'Process')
    Remove-Item -LiteralPath $root -Force -Recurse -ErrorAction SilentlyContinue
}
