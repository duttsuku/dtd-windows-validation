param([Parameter(Mandatory)][string]$Workspace)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or
    $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or !$env:RUNNER_TEMP) { throw 'Hosted owned UV edit cases only.' }
$work=(Resolve-Path -LiteralPath $Workspace).Path
$parent=(Resolve-Path -LiteralPath $env:RUNNER_TEMP).Path
$prefix=$parent.TrimEnd([IO.Path]::DirectorySeparatorChar)+[IO.Path]::DirectorySeparatorChar
if (!$work.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) { throw 'Expected disposable Windows build.' }
$root=Join-Path $parent ('dtd-uv-edit-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $root
$exe=Join-Path $work 'source/out/ci/build/Release/MikuDanceStudio.exe'
$config=Join-Path (Split-Path -Parent $exe) 'Data/mmconfig.ini'
$fixture=Join-Path $root 'fixture'
$tools=$PSScriptRoot
$names=@('DTD_PMX_UV_TAPE','DTD_PMX_UV_TAPE_NONCE','DTD_PMX_UV_TAPE_FIXTURE','DTD_PMX_UV_TAPE_OUTPUT',
  'DTD_PMX_UV_FIRST_MORPH','DTD_DIRECT_THREAD_PROBE','DTD_OWNED_UV_EDIT_DIR','MIKUDANCESTUDIO_AB_STABLE_CAPTURE','MIKUDANCESTUDIO_VB_DUMP_DIR')
$prior=@{}
function Read-PinnedOwnedHash([string]$f) {
 $it=Get-Item -LiteralPath $f -Force
 if ($it -isnot [IO.FileInfo] -or $it.LinkType -or ($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
    throw 'Expected regular owned validation input.'
 }
 return (Get-FileHash -LiteralPath $it.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
}
try {
 foreach ($k in $names) {
  $prior[$k]=[Environment]::GetEnvironmentVariable($k,'Process')
  [Environment]::SetEnvironmentVariable($k,$null,'Process')
 }
 if (Test-Path -LiteralPath $config) { throw 'Expected a fresh unmodified test config.' }
 $null=& python (Join-Path $tools 'make_pinned_uv_fixtures.py') $fixture
 $model=Join-Path $fixture 'uv-tiny.pmx'
 $motion=Join-Path $fixture 'shared-loop.vmd' # inherited identity gate only; never loaded or played
 $modelSha='0773fa52679a4ad33e5fd3d30c38ab82c252f0cccf1c3c3994744761c0df2c5c'
 $motionSha='da87b54443479c5b560a3df26c8e29deaf3fdade9f1321ffb5dba5c59fb5f92d'
 $exeSha=Read-PinnedOwnedHash $exe
 $env:DTD_DIRECT_THREAD_PROBE='0'
 $env:DTD_PMX_UV_TAPE='1'
 $cases=@()
 foreach ($tag in 'a1','b','a2') {
   if ((Read-PinnedOwnedHash $model) -cne $modelSha -or (Read-PinnedOwnedHash $motion) -cne $motionSha -or
       (Read-PinnedOwnedHash $exe) -cne $exeSha -or (Test-Path -LiteralPath $config)) { throw 'UV edit preflight drift.' }
   $dir=Join-Path $root $tag
   $null=New-Item -ItemType Directory -Path $dir
   $nonce=[guid]::NewGuid().ToString('N')
   $mode=if($tag -ceq 'b'){3}else{0}
   $env:DTD_PMX_UV_TAPE_NONCE=$nonce
   $env:DTD_PMX_UV_TAPE_FIXTURE=$model
   $env:DTD_PMX_UV_TAPE_OUTPUT=Join-Path $dir 'uv-load.bin'
   $env:DTD_PMX_UV_FIRST_MORPH=if ($mode -eq 3) {'1'} else {'0'}
   Write-Host "Owned held UV case: $tag"
   & "$tools/Smoke-PublicDTD.ps1" -Workspace $work -PoseDirectory $dir -ResidualScout -PmxCpuOnly -CpuGrid $model -CpuMotion $motion -OwnedUvEdit
   $row=Get-Content -LiteralPath (Join-Path $dir 'window.json') -Raw | ConvertFrom-Json -AsHashtable
   if (!(Test-Path -LiteralPath $env:DTD_PMX_UV_TAPE_OUTPUT -PathType Leaf) -or $row.stages.Count -ne 6 -or
       [int]$row.ui_tid -le 0 -or $row.ui_tid -ne $row.window_tid) { throw 'No sealed owned UV editor metadata.' }
   $row['nonce']=$nonce;$row['mode']=$mode;$row['fixture']=$modelSha;$row['fixture_after']=Read-PinnedOwnedHash $model
   $row['exe']=$exeSha;$row['exe_after']=Read-PinnedOwnedHash $exe;$row['child_exit_ok']=$true
   if ((Read-PinnedOwnedHash $motion) -cne $motionSha) { throw 'Owned workflow baseline motion changed.' }
   if (Test-Path -LiteralPath $config) {
     $ini=Get-Item -LiteralPath $config -Force
     if ($ini -isnot [IO.FileInfo] -or $ini.LinkType -or ($ini.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        throw 'Unsafe post-exit owned editor configuration.'
     }
     Remove-Item -LiteralPath $config -Force # Only the known newly-created file in this fresh build.
   }
   $cases+=$row
 }
 @{schema='DTD_OWNED_UV_EDIT_ABA_V1';untimed_owned=$true;exe=$exeSha;fixture=$modelSha;runs=$cases} |
   ConvertTo-Json -Depth 12 -Compress | Set-Content -LiteralPath (Join-Path $root 'manifest.json') -Encoding utf8
 python (Join-Path $tools 'verify_owned_uv_edit.py') $root
 if ($LASTEXITCODE -ne 0) { throw 'Held UV readback was not qualified.' }
} finally {
 foreach ($k in $prior.Keys) { [Environment]::SetEnvironmentVariable($k,$prior[$k],'Process') }
 Remove-Item -LiteralPath $root -Force -Recurse -ErrorAction SilentlyContinue
}
