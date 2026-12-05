param([Parameter(Mandatory)][string]$Workspace,[switch]$PmxObservedTeam,[switch]$PoseProbe,[switch]$ResidualProbe,[switch]$Core01DrawReopen,[switch]$StockPace,[switch]$StoppedPmx)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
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
if ($Core01DrawReopen) {
    if (!$ResidualProbe -or $PoseProbe -or $PmxObservedTeam -or $env:GITHUB_ACTIONS -cne 'true' -or
        $env:RUNNER_ENVIRONMENT -cne 'github-hosted') { throw 'Isolated CORE01 recipe required.' }
    $ownedCore=Join-Path $Root 'diagnostics/core01-native-reopen.patch'
    if ((Get-FileHash -LiteralPath $ownedCore).Hash.ToLowerInvariant() -cne '67375d2ee334bee0f89c57290362d235ba30e7fd4b4f391700986c2e72e748c5') {
        throw 'CORE01 diagnostic overlay byte mismatch.'
    }
    git -C $Source apply --check --whitespace=error-all $ownedCore
    git -C $Source apply $ownedCore
}
if ($StockPace) {
    if ($Core01DrawReopen -or $ResidualProbe -or $PoseProbe -or $PmxObservedTeam -or
        $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
        $env:GITHUB_REF_NAME -cne 'diagnostics/night-stock-pacing-qpc-20261206') { throw 'Isolated pacing recipe required.' }
    $diagnosticPins=[ordered]@{
        'stock-pacing-tape-v2-public17.patch'='01a5665a2794d6c2c81efc6f92657cbdfb281049b11e2518b75d490930a1c208'
        'stock-pacing-common-after-v2-public17.patch'='36d20892657c40aee314a405fa62e499a67d4ef53d407f0efec317edca03c4b7'
    }
    foreach($name in $diagnosticPins.Keys) {
        $diagnostic=Join-Path $Root ('diagnostics/'+$name)
        if((Get-FileHash -LiteralPath $diagnostic).Hash.ToLowerInvariant() -cne $diagnosticPins[$name]){
            throw 'Pacing isolated diagnostic byte mismatch.'
        }
        git -C $Source apply --check --whitespace=error-all $diagnostic
        git -C $Source apply $diagnostic
    }
}
if ($StoppedPmx) {
    if ($StockPace -or $Core01DrawReopen -or $ResidualProbe -or $PoseProbe -or $PmxObservedTeam -or
        $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
        $env:GITHUB_REF_NAME -cne 'diagnostics/night-stopped-pmx-no-input-20261206') { throw 'Isolated held STOP recipe required.' }
    $stopPatch=Join-Path $Root 'diagnostics/stopped-pmx-quiet-public.patch'
    if ((Get-FileHash -LiteralPath $stopPatch).Hash.ToLowerInvariant() -cne 'dc1b3ce826a29ee9d28074a111575a2ae2b8a15f39b0592d4d5403af6f9e34a4') {
        throw 'STOP isolated diagnostic byte mismatch.'
    }
    git -C $Source apply --check --whitespace=error-all $stopPatch
    git -C $Source apply $stopPatch
    Add-Content -LiteralPath (Join-Path $Source 'CMakeLists.txt') -Value "`ntarget_compile_definitions(mikudancestudio_core PUBLIC DTD_STOPPED_PMX_PROBE=1)"
}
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
    if ($Core01DrawReopen) { $pmxOpts+='-DDTD_OWNED_CORE01_REOPEN=ON' }
    if ($StockPace) { $pmxOpts+=@('-DDTD_VALIDATION_PACING_TAPE=ON','-DDTD_VALIDATION_PACING_COMMON=ON') }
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
