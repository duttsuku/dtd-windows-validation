#requires -Version 7.2
param([Parameter(Mandatory)][string]$Workspace,[switch]$EnableOwnedEagerVisual)
$ErrorActionPreference='Stop';$PSNativeCommandUseErrorActionPreference=$true
if(!$EnableOwnedEagerVisual -or !$IsWindows -or ![Environment]::Is64BitProcess -or !$env:RUNNER_TEMP -or
   $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or
   $env:RUNNER_ENVIRONMENT -cne 'github-hosted'){throw 'owned_uv_eager_hosted_only'}
$temp=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd('\')+'\'
$work=(Resolve-Path -LiteralPath $Workspace).Path
if(!$work.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase)){throw 'owned_uv_eager_work_scope'}
$case=Join-Path $temp ('dtd-uv-eager-visual-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $case
$model=Join-Path $work 'model/UvContrastProbe.pmx'
$fx=Join-Path $work 'effect/UvContrastProbe.fx'
$raster=Join-Path $work 'renders'
$exe=Join-Path $work 'source/out/ci/build/Release/MikuDanceStudio.exe'
$asset=Join-Path $case 'authored'
$holds=[Collections.Generic.List[IO.FileStream]]::new()
$own=[Collections.Generic.List[string]]::new()
$keys=@('DTD_OWNED_UV_CONTRAST_SCOPE','DTD_DIRECT_THREAD_PROBE','DTD_PMX_UV_TAPE','DTD_PMX_UV_TAPE_VISUAL',
   'DTD_PMX_UV_TAPE_NONCE','DTD_PMX_UV_TAPE_FIXTURE','DTD_PMX_UV_TAPE_OUTPUT','DTD_PMX_UV_FIRST_MORPH',
   'DTD_PMX_UV_LATE_MORPH','DTD_OWNED_UV_EDIT_DIR')
$save=@{};foreach($k in $keys){$save[$k]=[Environment]::GetEnvironmentVariable($k,'Process')}
function Sha([string]$path){return (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()}
function Pin([string]$path,[string]$digest){
   $f=Get-Item -LiteralPath $path
   if($f -isnot [IO.FileInfo] -or $f.LinkType -or !$f.Length){throw 'owned_uv_eager_asset_scope'}
   $holds.Add([IO.File]::Open($f.FullName,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read))
   if((Sha $path) -cne $digest){throw 'owned_uv_eager_input_pin'}
}
try {
    foreach($name in 'model','effect','renders'){
        $p=Join-Path $work $name
        if(Test-Path -LiteralPath $p){throw 'owned_uv_eager_scope_not_fresh'}
        $null=New-Item -ItemType Directory -Path $p
        $own.Add($p)
    }
    $null=& python (Join-Path $PSScriptRoot 'make_owned_uv_contrast.py') (Join-Path $PSScriptRoot 'make_owned_uv_colors.py') --output $asset
    Move-Item -LiteralPath (Join-Path $asset 'model/UvContrastProbe.pmx') -Destination $model
    Move-Item -LiteralPath (Join-Path $asset 'effect/UvContrastProbe.fx') -Destination $fx
    $pe=Sha $exe
    $modelPin='5d586c951e75c80fde661719efaf75ac139323cfcf5cc44664f291e41ca619c9'
    $fxPin='41459eef43554636d7f04ffabf41e6cac39195c543ad2c19d97f9ebb697f0bbd'
    Pin $exe $pe;Pin $model $modelPin;Pin $fx $fxPin
    $env:DTD_DIRECT_THREAD_PROBE='0'
    $env:DTD_OWNED_UV_CONTRAST_SCOPE='1'
    $env:DTD_PMX_UV_TAPE='1'
    $env:DTD_PMX_UV_TAPE_VISUAL='1'
    $env:DTD_PMX_UV_TAPE_FIXTURE=$model
    foreach($k in 'DTD_PMX_UV_LATE_MORPH','DTD_OWNED_UV_EDIT_DIR'){[Environment]::SetEnvironmentVariable($k,$null,'Process')}
    $rows=@();$images=@();$newborn=0
    foreach($arm in 'a1','b','a2'){
        if(Get-ChildItem -Force -LiteralPath $raster | Select-Object -First 1){throw 'owned_uv_eager_old_pixels'}
        $scope=Join-Path $case $arm;$pose=Join-Path $scope 'pose'
        $null=New-Item -ItemType Directory -Path $scope
        $null=New-Item -ItemType Directory -Path $pose
        $nonce=[guid]::NewGuid().ToString('N')
        $env:DTD_PMX_UV_TAPE_NONCE=$nonce
        $tape=Join-Path $scope 'uv-load.bin'
        $env:DTD_PMX_UV_TAPE_OUTPUT=$tape
        $env:DTD_PMX_UV_FIRST_MORPH=if($arm -ceq 'b'){'1'}else{'0'}
        $ex0=Sha $exe;$m0=Sha $model;$f0=Sha $fx
        if($ex0 -cne $pe -or $m0 -cne $modelPin -or $f0 -cne $fxPin){throw 'owned_uv_eager_input_changed_before'}
        & (Join-Path $PSScriptRoot 'Smoke-PublicDTD-UvContrastHeld.ps1') -Workspace $work -PoseDirectory $pose -ResidualScout -PmxCpuOnly -CpuGrid $model
        $w=Get-Content -LiteralPath (Join-Path $pose 'window.json') -Raw|ConvertFrom-Json
        if($w.owned_uv_contrast_captured -ne $true -or $w.pid -lt 1 -or $w.window_tid -lt 1 -or
           $w.process_created_100ns -le $newborn){throw 'owned_uv_eager_actor'}
        $actualTape=Get-Item -LiteralPath $tape
        if($actualTape -isnot [IO.FileInfo] -or $actualTape.LinkType -or $actualTape.Length -ne 284){throw 'owned_uv_eager_loader_receipt'}
        $r=@(& python (Join-Path $PSScriptRoot 'qualify_owned_uv_contrast.py') $raster)
        if($r.Count -ne 1 -or (($r[0]|ConvertFrom-Json).status -cne 'candidate-contrasting-uv-both-morphs')){throw 'owned_uv_eager_per_arm_visual'}
        $digests=@(& python (Join-Path $PSScriptRoot 'freeze_owned_uv_exact_rgb.py') $raster)
        if($digests.Count -ne 1){throw 'owned_uv_eager_full_rgb_receipt'}
        $g=$digests[0]|ConvertFrom-Json
        if($g.rgb_hashes.Count -ne 8 -or $g.dimensions.Count -ne 2){throw 'owned_uv_eager_full_rgb_shape'}
        $images+=@{sha=($g.rgb_hashes -join '|');dims=($g.dimensions -join '|')}
        $ex1=Sha $exe;$m1=Sha $model;$f1=Sha $fx
        if($ex1 -cne $pe -or $m1 -cne $modelPin -or $f1 -cne $fxPin){throw 'owned_uv_eager_input_changed_after'}
        $rows+=@{phase=$arm;nonce=$nonce;pid=$w.pid;tid=$w.window_tid;birth=$w.process_created_100ns;
                 exe_before=$ex0;exe_after=$ex1;model_before=$m0;model_after=$m1;fx_before=$f0;fx_after=$f1}
        $newborn=$w.process_created_100ns
        Get-ChildItem -LiteralPath $raster -Filter '*.png' | Remove-Item -Force
    }
    $wire=@{schema='DTD_UV_VISUAL_LOADER_ABA_V2';exe=$pe;model=$modelPin;fx=$fxPin;arms=$rows}
    $wire|ConvertTo-Json -Depth 7 -Compress|Set-Content -LiteralPath (Join-Path $case 'visual-loader.json') -Encoding utf8
    & python (Join-Path $PSScriptRoot 'qualify_owned_uv_visual_loader.py') $case
    if($images.Count -ne 3 -or $images[0].sha -cne $images[1].sha -or $images[0].sha -cne $images[2].sha -or
       $images[0].dims -cne $images[1].dims -or $images[0].dims -cne $images[2].dims){throw 'owned_uv_eager_full_rgb_mismatch'}
    Write-Host '{"status":"owned_uv_eager_visual_route_and_full_rgb_parity","actual_masks":[0,3,0],"exact_rgb_phases":8,"ordinary_both_morphs_each_arm":true,"timings":false}'
} finally {
    foreach($k in $keys){[Environment]::SetEnvironmentVariable($k,$save[$k],'Process')}
    foreach($f in $holds){$f.Dispose()}
    foreach($p in $own){Remove-Item -LiteralPath $p -Force -Recurse -ErrorAction SilentlyContinue}
    Remove-Item -LiteralPath $case -Force -Recurse -ErrorAction SilentlyContinue
}
