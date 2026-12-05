param([Parameter(Mandatory)][string]$Workspace,[switch]$PmxObservedTeam,[switch]$PoseProbe,[switch]$ResidualProbe,[switch]$OwnedVmdProbe,[switch]$VmdPackedProbe,[switch]$VmdBoundaryProbe,[switch]$VmdMultisectionProbe,[switch]$OwnedVmdReimport,[switch]$OwnedVmdGeneric,[switch]$OwnedVgn03)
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
if ($OwnedVmdProbe) {
    if (!$ResidualProbe) { throw 'Owned VMD probe requires its separate native observer lane.' }
    Copy-Item -LiteralPath (Join-Path $Root 'diagnostics/VmdTailTrial.hpp') -Destination (Join-Path $Source 'include/mikudancestudio/VmdTailTrial.hpp')
    Copy-Item -LiteralPath (Join-Path $Root 'diagnostics/VmdBoneTape.hpp') -Destination (Join-Path $Source 'include/mikudancestudio/VmdBoneTape.hpp')
    foreach ($name in 'vmd-tail.patch','vmd-tape.patch') {
        $p=Join-Path $Root ('diagnostics/'+$name)
        git -C $Source apply --check $p
        git -C $Source apply $p
    }
    Add-Content -LiteralPath (Join-Path $Source 'CMakeLists.txt') -Value "`ntarget_compile_definitions(mikudancestudio_core PRIVATE DTD_VALIDATION_VMD_TAIL_HINT=1 DTD_VALIDATION_VMD_BONE_TAPE=1)"
}
if ($VmdPackedProbe) {
    if (!$OwnedVmdProbe) { throw 'Packed VMD checking requires its existing owned evidence scope.' }
    foreach ($name in 'VmdPackedBoneTrial.hpp','VmdPackedEvidence.hpp') {
        Copy-Item -LiteralPath (Join-Path $Root ('diagnostics/'+$name)) -Destination (Join-Path $Source ('include/mikudancestudio/'+$name))
    }
    foreach ($name in 'vmd-packed-read.patch','vmd-packed-evidence.patch') {
        $p=Join-Path $Root ('diagnostics/'+$name)
        git -C $Source apply --check $p
        git -C $Source apply $p
    }
    Add-Content -LiteralPath (Join-Path $Source 'CMakeLists.txt') -Value "`ntarget_compile_definitions(mikudancestudio_core PRIVATE DTD_VALIDATION_VMD_PACKED_BONES=1 DTD_VALIDATION_VMD_PACKED_EVIDENCE=1)"
}
if ($VmdMultisectionProbe) {
    if (!$VmdPackedProbe -or $VmdBoundaryProbe) { throw 'Select the isolated owned multisection lane.' }
    foreach ($name in 'VmdMultisectionTape.hpp','VmdMultisectionPackedReader.hpp','VmdMultisectionCallerTape.hpp') {
        Copy-Item -LiteralPath (Join-Path $Root ('diagnostics/'+$name)) -Destination (Join-Path $Source ('include/mikudancestudio/'+$name))
    }
    foreach ($name in 'reader-profile.patch','multisection-tape.patch','multisection-caller.patch') {
        $p=Join-Path $Root ('diagnostics/'+$name)
        git -C $Source apply --check $p
        git -C $Source apply $p
    }
    Add-Content -LiteralPath (Join-Path $Source 'CMakeLists.txt') -Value "`ntarget_compile_definitions(mikudancestudio_core PRIVATE DTD_VALIDATION_VMD_MULTISECTION=1)"
}
if ($OwnedVmdReimport) {
    if (!$VmdMultisectionProbe -or $VmdBoundaryProbe) { throw 'Reimport proof requires the exact owned multisection lane.' }
    Copy-Item -LiteralPath (Join-Path $Root 'diagnostics/VmdMultisectionReimportTape.hpp') -Destination (Join-Path $Source 'include/mikudancestudio/VmdMultisectionReimportTape.hpp')
    $p=Join-Path $Root 'diagnostics/vmd-frame41-reimport.patch'
    git -C $Source apply --check --whitespace=error $p
    git -C $Source apply --whitespace=error $p
    $p=Join-Path $Root 'diagnostics/vmd-frame41-snapshot.patch'
    git -C $Source apply --check --whitespace=error $p
    git -C $Source apply --whitespace=error $p
    Add-Content -LiteralPath (Join-Path $Source 'CMakeLists.txt') -Value "`ntarget_compile_definitions(mikudancestudio_core PRIVATE DTD_VALIDATION_VMD_REIMPORT=1 DTD_VALIDATION_VMD_REIMPORT_SNAPSHOT=1)"
}
if ($VmdBoundaryProbe) {
    if (!$VmdPackedProbe) { throw 'Packed boundary requires both owned observers.' }
    $p=Join-Path $Root 'diagnostics/vmd-boundary.patch'
    git -C $Source apply --check $p
    git -C $Source apply $p
    Copy-Item -LiteralPath (Join-Path $Root 'diagnostics/VmdPackedBoneBoundaryTrial.hpp') -Destination (Join-Path $Source 'include/mikudancestudio/VmdPackedBoneTrial.hpp') -Force
    Copy-Item -LiteralPath (Join-Path $Root 'diagnostics/VmdPackedBoundaryTape.hpp') -Destination (Join-Path $Source 'include/mikudancestudio/VmdPackedBoundary.hpp')
    Add-Content -LiteralPath (Join-Path $Source 'CMakeLists.txt') -Value "`ntarget_compile_definitions(mikudancestudio_core PRIVATE DTD_VALIDATION_VMD_PACKED_BOUNDARY=1)"
}
if ($OwnedVmdGeneric) {
    if (!$ResidualProbe -or $OwnedVmdProbe -or $VmdPackedProbe -or $VmdMultisectionProbe -or $VmdBoundaryProbe -or $OwnedVmdReimport) {
        throw 'Select only the generic owned motion lane.'
    }
    foreach ($name in 'generic-integrated-receipt.patch','generic-history.patch','generic-pmx-family.patch') {
        $p=Join-Path $Root ("diagnostics/"+$name)
        git -C $Source apply --check --whitespace=error-all $p
        git -C $Source apply --whitespace=error-all $p
    }
    Add-Content -LiteralPath (Join-Path $Source 'CMakeLists.txt') -Value "`ntarget_compile_definitions(mikudancestudio_core PRIVATE DTD_VALIDATION_VMD_LEGACY_GENERIC_SNAPSHOT=1 DTD_VALIDATION_VMD_GENERIC_RECEIPT=1 DTD_VALIDATION_VMD_GENERIC_HISTORY=1)"
}
if ($OwnedVgn03) {
    if (!$ResidualProbe -or $PmxObservedTeam -or $PoseProbe -or $OwnedVmdProbe -or
        $VmdPackedProbe -or $VmdBoundaryProbe -or $VmdMultisectionProbe -or $OwnedVmdReimport -or $OwnedVmdGeneric) {
        throw 'Select only the isolated VGN03 lane.'
    }
    foreach ($name in 'generic-integrated-receipt.patch','generic-history.patch','generic-pmx-family.patch','owned-vgn03.patch') {
        $p=Join-Path $Root ("diagnostics/"+$name)
        git -C $Source apply --check $p
        git -C $Source apply $p
    }
    Add-Content -LiteralPath (Join-Path $Source 'CMakeLists.txt') -Value (
        [Environment]::NewLine+'target_compile_definitions(mikudancestudio_core PRIVATE DTD_VALIDATION_VMD_LEGACY_GENERIC_SNAPSHOT=1 DTD_VALIDATION_VMD_GENERIC_RECEIPT=1 DTD_VALIDATION_VMD_GENERIC_HISTORY=1 DTD_VALIDATION_VMD_WHOLE_IMAGE=1 DTD_VALIDATION_VMD_VGN03_STOCK_HISTORY_ONLY=1)')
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
