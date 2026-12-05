param([Parameter(Mandatory)][string]$Workspace,[switch]$PmxObservedTeam,[switch]$PoseProbe,[switch]$ResidualProbe,[switch]$OwnedUvProbe,[switch]$OwnedUvLateProbe,[switch]$EnableHeldModerateVisual)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (!$EnableHeldModerateVisual -or !$ResidualProbe -or !$OwnedUvProbe -or !$OwnedUvLateProbe -or $PoseProbe -or $PmxObservedTeam) { throw 'Use only the explicit held moderate late build.' }
if (!$IsWindows) { throw 'This native DirectX 9 build requires Windows.' }
$Root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$Assets=Join-Path $Root 'assets'
$Work=[IO.Path]::GetFullPath($Workspace)
if (Test-Path -LiteralPath $Work) { throw 'Choose a new temporary build directory.' }
$null=New-Item -ItemType Directory -Path $Work
$Source=Join-Path $Work 'source'
$Pack=Join-Path $Work 'public-pack'
$pin='1e07d1c3ea61921c5a6c3d928fb9bdee4563955b'
git init -q $Source
git -C $Source -c core.autocrlf=false fetch -q --depth=1 https://github.com/jstzwj/MikuDanceStudio.git $pin
git -C $Source -c core.autocrlf=false checkout -q --detach FETCH_HEAD
if ((git -C $Source rev-parse HEAD).Trim() -cne $pin) { throw 'Wrong MDS source revision.' }
$PatchRoot=Join-Path $Root 'patches'
$order=Get-Content -LiteralPath (Join-Path $PatchRoot 'order.txt')
if (@($order).Count -ne 17) { throw 'Expected the seventeen DTD product diffs.' }
foreach ($name in $order) {
    if ($name -cnotmatch '^dtd-[a-z-]+\.patch$') { throw 'Unexpected patch entry.' }
    $p=Join-Path $PatchRoot $name
    git -C $Source apply --check $p
    git -C $Source apply $p
}
$PublicPatch=Join-Path $Assets 'dtd-public-resource-selection.patch'
git -C $Source apply --check $PublicPatch
git -C $Source apply $PublicPatch
if ($PmxObservedTeam) {
    $pmxProbe=Join-Path $Root 'diagnostics/pmx-observed-team.patch'
    git -C $Source apply --check $pmxProbe
    git -C $Source apply $pmxProbe
}

if ($PoseProbe) {
    $poseProbePatch=Join-Path $Root 'diagnostics/pose_probe.patch'
    git -C $Source apply --check $poseProbePatch
    git -C $Source apply $poseProbePatch
}
if ($ResidualProbe) {
    if ($PoseProbe -or $PmxObservedTeam) { throw 'Select one standalone diagnostic configuration.' }
    foreach ($name in 'pipeline.patch','pump.patch','adapter.patch') {
        $diag=Join-Path $Root ("diagnostics/"+$name)
        git -C $Source apply --check $diag
        git -C $Source apply $diag
    }
}
if ($OwnedUvProbe) {
    if (!$ResidualProbe) { throw 'Owned UV probe requires separate hosted observation configuration.' }
    foreach ($name in 'uv-first-additional-morph.patch','uv-tape.patch') {
        $p=Join-Path $Root ('diagnostics/'+$name)
        git -C $Source apply --check $p
        git -C $Source apply $p
    }
    Copy-Item -LiteralPath (Join-Path $Root 'diagnostics/PmxUvTape.hpp') -Destination (Join-Path $Source 'include/mikudancestudio/PmxUvTape.hpp')
    Add-Content -LiteralPath (Join-Path $Source 'CMakeLists.txt') -Value "`ntarget_compile_definitions(mikudancestudio_core PRIVATE DTD_VALIDATION_PMX_UV_FIRST_MORPH=1 DTD_VALIDATION_PMX_UV_TAPE=1)"
}
if ($OwnedUvLateProbe) {
    if (!$OwnedUvProbe) { throw 'Late UV is limited to the native owned probe.' }
    foreach ($name in 'uv-late.patch','uv-late-guard.patch') {
        $p=Join-Path $Root ('diagnostics/'+$name)
        git -C $Source apply --check $p
        git -C $Source apply $p
    }
}
$generator=Join-Path $PSScriptRoot 'dtd-uv-moderate-late-header-generate.py'
$headerDonor=Join-Path $Root 'diagnostics/PmxUvTape.hpp'
$lateGuard=Join-Path $Root 'diagnostics/uv-late-guard.patch'
$heldTarget=Join-Path $Source 'include/mikudancestudio/PmxUvTape.hpp'
# Binary stdout, no PowerShell encoding or newline conversion. The generator applies
# its own exact donor checks. Actual product/late patches have already applied and passed.
python -B -c 'import pathlib,subprocess,sys; g,b,p,t=sys.argv[1:]; r=subprocess.check_output([sys.executable,"-B",g,b,p]); assert b"moderate_visual_case" in r; pathlib.Path(t).write_bytes(r)' $generator $headerDonor $lateGuard $heldTarget
Copy-Item -LiteralPath (Join-Path $Assets 'cmake/DtdPublicResourceGuard.cmake') -Destination (Join-Path $Source 'cmake/DtdPublicResourceGuard.cmake')
git -C $Source diff --check
# This is a new temporary tree. Clear known stock resource payloads before configure;
# the authored resource compilation must work without them.
foreach ($name in @('res/assets','res/templates','res/gen_resources.res','res/gen_resources_x64.res',
                     'res/mmd_manifest.xml','res/mmd_manifest_x64.xml',
                     'third_party/mmeffect/res/MMEffect.rc','third_party/mmeffect/res/res_mme.ico')) {
    $item=Join-Path $Source $name
    if (Test-Path -LiteralPath $item) { Remove-Item -LiteralPath $item -Force -Recurse }
}
python (Join-Path $Assets 'stage_public_build.py') $Pack
Push-Location -LiteralPath $Source
try {
    if ((conan --version) -cne 'Conan version 2.27.1') { throw 'Conan 2.27.1 is required.' }
    $env:CONAN_HOME=Join-Path $Work 'conan'
    conan profile detect
    conan create recipes/bullet275 --profile:all profiles/x64 -s compiler.cppstd=17 -s build_type=Release --build=missing '--lockfile='
    conan install . --profile:all profiles/x64 -s compiler.cppstd=17 -s build_type=Release --build=missing '--lockfile=' --output-folder=out/ci
    $Toolchain=Join-Path $Source 'out/ci/build/generators/conan_toolchain.cmake'
    $pmxOpts=@()
    if ($PmxObservedTeam) { $pmxOpts+='-DDTD_VALIDATION_PMX_SKINNING_DIAG=ON' }
    if ($PoseProbe) { $pmxOpts+='-DDTD_VALIDATION_POSE_PROBE=ON' }
    if ($ResidualProbe) { $pmxOpts+='-DDTD_VALIDATION_PUMP_PROBE=ON' }
    cmake -S . -B out/ci/build -G 'Visual Studio 17 2022' -A x64 "-DCMAKE_TOOLCHAIN_FILE=$Toolchain" -DBUILD_TESTING=OFF -DMIKUDANCESTUDIO_DIAG=OFF -DDTD_PUBLIC_VALIDATION=ON "-DDTD_PUBLIC_RESOURCE_DIR=$Pack" @pmxOpts
    cmake --build out/ci/build --config Release --target MikuDanceStudio MMDxShow --parallel 4
    $release=Join-Path $Source 'out/ci/build/Release'
    $data=Join-Path $release 'Data'
    $null=New-Item -ItemType Directory -Force -Path $data
    Copy-Item -LiteralPath (Join-Path $release 'MMDxShow.dll') -Destination $data
    $exe=Join-Path $release 'MikuDanceStudio.exe'
    python (Join-Path $PSScriptRoot 'verify_public_executable.py') $exe $Pack
    Write-Host 'PASS: public DTD executable built and inspected'
} finally { Pop-Location }
