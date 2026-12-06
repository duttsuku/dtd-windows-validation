$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
$pin='036faa32dd529e1885bfcf0629c2c6a99319ccb5'
if (!$IsWindows -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:RUNNER_ARCH -cne 'X64' -or $env:GITHUB_REPOSITORY -cne 'duttsuku/dtd-windows-validation' -or $env:GITHUB_REF -cne 'refs/heads/probe/builtin-shadow-20261206' -or $env:GITHUB_RUN_ATTEMPT -cne '1' -or $env:GITHUB_EVENT_NAME -cne 'push') { throw 'Wrong runner or event' }
$ev=Get-Content -Raw -LiteralPath $env:GITHUB_EVENT_PATH | ConvertFrom-Json
if ($ev.repository.private -isnot [bool] -or $ev.repository.private -or $ev.created -ne $false -or $ev.deleted -ne $false -or $ev.before -cne $pin -or $ev.after -cne $env:GITHUB_SHA) { throw 'Wrong branch push' }
$root=(Resolve-Path -LiteralPath $env:GITHUB_WORKSPACE).Path
if ((git -C $root rev-list --parents -n 1 HEAD).Trim() -cne "$($env:GITHUB_SHA) $pin") { throw 'Wrong parent' }
$changed=@(git -C $root diff --name-only $pin HEAD)
$expected=@('.github/workflows/windows-owned-shadow.yml','tools/owned-shadow/Run-HostedShadow.ps1')
if (Compare-Object $changed $expected -CaseSensitive) { throw 'Unexpected changed path' }
$tools=Join-Path $root 'tools'
$publicCoverage=Join-Path $tools 'owned-coverage'
$publicMaterials=Join-Path $tools 'owned-materials'
$known=Join-Path $tools 'Invoke-PublicDtdCpuAba.ps1'
$tok=$null;$errs=$null
$ast=[System.Management.Automation.Language.Parser]::ParseFile($known,[ref]$tok,[ref]$errs)
$only=@($ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.StringConstantExpressionAst] -and $node.Value -match 'public static class DtdCpuWindow' },$true))
if ($errs.Count -or $only.Count -ne 1) { throw 'Exact stock motion dialog helper not recognized' }
Add-Type -TypeDefinition $only[0].Value
$startupHelper=Join-Path $tools 'Smoke-PublicDTD.ps1'
$tok=$null;$errs=$null
$startupAst=[System.Management.Automation.Language.Parser]::ParseFile($startupHelper,[ref]$tok,[ref]$errs)
$startupOnly=@($startupAst.FindAll({ param($node) $node -is [System.Management.Automation.Language.StringConstantExpressionAst] -and $node.Value -match 'public static class DtdPublicWindow' },$true))
if ($errs.Count -or $startupOnly.Count -ne 1) { throw 'Exact pinned public startup helper not recognized' }
Add-Type -TypeDefinition $startupOnly[0].Value
Add-Type -Path (Join-Path $publicCoverage 'CoverageWindow.cs')
Add-Type -AssemblyName System.Drawing
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class OwnedShadowGuard {
 [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
 [DllImport("user32.dll")] private static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] private static extern bool IsWindowEnabled(IntPtr h);
 [DllImport("user32.dll")] private static extern IntPtr GetMenu(IntPtr h);
 [DllImport("user32.dll")] private static extern uint GetMenuState(IntPtr h,uint id,uint flags);
 [DllImport("user32.dll")] private static extern IntPtr GetDlgItem(IntPtr h,int id);
 [DllImport("user32.dll", EntryPoint="SendMessageTimeoutW")] private static extern IntPtr SendTimeout(IntPtr h,uint msg,IntPtr w,IntPtr l,uint flags,uint ms,out IntPtr r);
 [DllImport("user32.dll", EntryPoint="PostMessageW")] private static extern bool PostMessage(IntPtr h,uint msg,IntPtr w,IntPtr l);
 private static void RequireOwner(IntPtr h,uint expected) {
    uint owner;
    if(h==IntPtr.Zero || GetWindowThreadProcessId(h,out owner)==0 || owner!=expected || GetForegroundWindow()!=h || !IsWindowEnabled(h))
      throw new InvalidOperationException("Wrong foreground native editor");
 }
 public static void RequireModeOne(IntPtr h,uint expected) {
   RequireOwner(h,expected);
   for(int id=562;id<=564;++id) {
      IntPtr c=GetDlgItem(h,id), value;
      uint owner;
      if(c==IntPtr.Zero || GetWindowThreadProcessId(c,out owner)==0 || owner!=expected ||
         SendTimeout(c,0xF0,IntPtr.Zero,IntPtr.Zero,0x22,1000,out value)==IntPtr.Zero ||
         value.ToInt64()!=(id==563?1:0))
        throw new InvalidOperationException("Native self-shadow track Mode 1 not proven");
   }
 }
 public static bool MenuOn(IntPtr h,uint expected) {
   RequireOwner(h,expected);
   IntPtr m=GetMenu(h); uint state=GetMenuState(m,279,0);
   if(m==IntPtr.Zero || state==UInt32.MaxValue || (state&3)!=0) throw new InvalidOperationException("Self shadow feature unavailable");
   return (state&8)!=0;
 }
 public static void StartFromDefaultOn(IntPtr h,uint expected,bool wanted) {
   RequireModeOne(h,expected);
   if(!MenuOn(h,expected)) throw new InvalidOperationException("Fresh stock default shadow ON not observed");
   if(!wanted && !PostMessage(h,0x0111,new IntPtr(279),IntPtr.Zero))
     throw new InvalidOperationException("Owned fixture cannot switch off self shadow");
 }
}
'@
. (Join-Path $publicCoverage 'GraphicsOnly.ps1')
$work=Join-Path $env:RUNNER_TEMP 'dtd-owned-shadow'
$null=New-Item -ItemType Directory $work
$build=Join-Path $work 'build'
$fixtures=Join-Path $work 'fixtures'
python (Join-Path $publicCoverage 'make_coverage.py') $fixtures
$fixed=@{
  'CoverageRig.pmx'='44c5ff59240774542e30a65f0d607f237477f4418445f65b7f11045893b1eb3d'
  'CoverageMotion.vmd'='f4a766b287b331cdbb344d348b2155d4f46ed5bced35af728e29e95e33465c50'
  'CoverageFar.vmd'='31fc49dc9c61d9ae97e700743b736fd0687529a66e4c0d72858896d9cbcb5129'
}
foreach($name in $fixed.Keys){if((Get-FileHash -LiteralPath (Join-Path $fixtures $name) -Algorithm SHA256).Hash -ine $fixed[$name]){throw 'Owned stimulus pin mismatch'}}
python -m pip install --disable-pip-version-check -r (Join-Path $root 'requirements-windows.txt')
& (Join-Path $tools 'Build-PublicDTD.ps1') -Workspace $build
& (Join-Path $publicCoverage 'Install-OwnedDx9Runtime.ps1') $work
$release=Join-Path $build 'source/out/ci/build/Release'
$editorDigest=(Get-FileHash -LiteralPath (Join-Path $release 'MikuDanceStudio.exe') -Algorithm SHA256).Hash
$companionDigest=(Get-FileHash -LiteralPath (Join-Path $release 'Data/MMDxShow.dll') -Algorithm SHA256).Hash
function Load-OwnedMotion([IntPtr]$h,[uint32]$editorId,[string]$file) {
  [DtdCpuWindow]::OpenMotionPicker($h)
  $timeout=[Diagnostics.Stopwatch]::StartNew()
  do { Start-Sleep -Milliseconds 125; $dialog=[DtdCpuWindow]::FindMotionPicker($h,$editorId) } until ($dialog -ne [IntPtr]::Zero -or $timeout.Elapsed.TotalSeconds -ge 10)
  if ($dialog -eq [IntPtr]::Zero) { throw 'Owned motion picker unavailable' }
  $pickerBefore=$dialog
  [DtdCpuWindow]::SubmitMotionPicker($h,$editorId,$pickerBefore,$file)
  $timeout.Restart()
  do {
    Start-Sleep -Milliseconds 125
    $dialog=[DtdCpuWindow]::FindMotionPicker($h,$editorId)
    if ($dialog -ne [IntPtr]::Zero -and $dialog -ne $pickerBefore) { throw 'Owned motion reader showed an unexpected separate validation dialog' }
    if ($dialog -eq [IntPtr]::Zero -and [DtdPublicWindow]::IsWindowEnabled($h)) { break }
  } while ($timeout.Elapsed.TotalSeconds -lt 10)
  if (![DtdPublicWindow]::IsWindowEnabled($h)) { throw 'Owned motion load left an unexpected native dialog' }
  if ($dialog -ne [IntPtr]::Zero) { throw 'Owned motion picker did not close' }
}
$rows=@();$stills=@();$layout=$null
foreach($leg in @('A1','B','A2')) {
  $wantShadow=$leg -eq 'B'
  $name='CoverageFar.vmd'
  $legRoot=Join-Path $work $leg; $data=Join-Path $legRoot 'Data'
  $null=New-Item -ItemType Directory -Force -Path $data
  Copy-Item -LiteralPath (Join-Path $release 'MikuDanceStudio.exe') -Destination $legRoot
  Copy-Item -LiteralPath (Join-Path $release 'Data/MMDxShow.dll') -Destination $data
  $exe=Join-Path $legRoot 'MikuDanceStudio.exe'; $p=$null
  if ((Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash -cne $editorDigest -or
      (Get-FileHash -LiteralPath (Join-Path $data 'MMDxShow.dll') -Algorithm SHA256).Hash -cne $companionDigest) { throw 'Editor or companion differs across legs' }
  $model=Join-Path $fixtures 'CoverageRig.pmx'
  $snap=Join-Path $legRoot 'owned-view.bmp'; $stills+= $snap
  try {
    # Pinned helper matches only exact same-PID startup notices and the exact owned PMX.
    $p=Start-Process -FilePath $exe -WorkingDirectory $legRoot -PassThru
    $editorId=[uint32]$p.Id
    $timeout=[Diagnostics.Stopwatch]::StartNew()
    $audioNotice=$false; $opened=$false; $sent=$false; $comment=$false; $ready=$false; $h=[IntPtr]::Zero
    do {
      Start-Sleep -Milliseconds 200
      $p.Refresh()
      if($p.HasExited) { throw 'Editor exited at startup' }
      if(!$audioNotice -and [DtdPublicWindow]::AcknowledgeNoAudio($editorId)) {
        $audioNotice=$true
      }
      $h=[DtdPublicWindow]::FindEditor($editorId)
      if($h -eq [IntPtr]::Zero -or ![DtdPublicWindow]::IsWindowVisible($h)) { continue }
      if(!$opened -and [DtdPublicWindow]::IsWindowEnabled($h)) {
        if(![DtdPublicWindow]::OpenModelPicker($h,$editorId)) { throw 'Owned model picker open was rejected' }
        $opened=$true
        continue
      }
      if($opened -and !$sent) {
        $picker=[DtdPublicWindow]::FindModelPicker($h,$editorId)
        if($picker -ne [IntPtr]::Zero) {
          [DtdPublicWindow]::SubmitModelPicker($h,$editorId,$picker,$model)
          $sent=$true
        }
      }
      if($sent -and !$comment -and [DtdPublicWindow]::ConfirmFixtureDialog($editorId,'Owned projection grid')) {
        $comment=$true
      }
      if($sent -and $comment -and [DtdPublicWindow]::IsWindowEnabled($h) -and [CoverageWindow]::ModelModes($h) -eq 2) {
        $ready=$true
        break
      }
    } while ($timeout.Elapsed.TotalSeconds -lt 40)
    Write-Host "SHADOW_ROUTE leg=$leg audio_notice=$audioNotice picker_open=$opened path_submitted=$sent owned_confirm=$comment ready=$ready"
    if(!$ready) { throw 'Exact visible owned-model editor route not qualified' }
    [CoverageWindow]::Restore($h)
    Start-Sleep -Milliseconds 250
    $tid=[DtdCpuWindow]::EditorThread($h,$editorId)
    if (![CoverageWindow]::VisibleOwned($h,$editorId) -or [CoverageWindow]::ModelModes($h) -ne 2 -or [CoverageWindow]::Frame($h) -ne 0 -or [DtdCpuWindow]::PlayState($h) -or [DtdCpuWindow]::MenuChecked($h,299,0)) { throw 'Expected owned normal editor and stopped frame zero' }
    if ([DtdCpuWindow]::MenuChecked($h,40006,40020)) { [DtdCpuWindow]::ToggleMme($h); Start-Sleep -Milliseconds 500 }
    if ([DtdCpuWindow]::MenuChecked($h,40006,40020)) { throw 'MME-off control failed' }
    [CoverageWindow]::Select($h,0); Start-Sleep -Milliseconds 250
    if ([CoverageWindow]::Mode($h) -ne 0) { throw 'Camera pane absent' }
    Load-OwnedMotion $h $editorId (Join-Path $fixtures $name)
    [CoverageWindow]::Select($h,1); Start-Sleep -Milliseconds 250
    if ([CoverageWindow]::Mode($h) -ne 1) { throw 'Model pane absent' }
    Load-OwnedMotion $h $editorId (Join-Path $fixtures 'CoverageMotion.vmd')
    [CoverageWindow]::Select($h,0); Start-Sleep -Milliseconds 500
    if ([CoverageWindow]::Mode($h) -ne 0 -or [CoverageWindow]::Frame($h) -ne 0) { throw 'Invalid initial camera/model frame' }
    if (![CoverageWindow]::VisibleOwned($h,$editorId)) { throw 'Owned foreground lost before stop-mode qualification' }
    [OwnedShadowGuard]::StartFromDefaultOn($h,$editorId,$wantShadow)
    Start-Sleep -Milliseconds 250
    if ([OwnedShadowGuard]::MenuOn($h,$editorId) -ne $wantShadow -or [DtdCpuWindow]::MenuChecked($h,40006,40020)) { throw 'Synthetic self-shadow/MME configuration did not apply' }
    [OwnedShadowGuard]::RequireModeOne($h,$editorId)
    [CoverageWindow]::RequireStopAtCursor($h)
    $before=Get-CoverageView $h $editorId $snap
    if ($null -eq $layout) { $layout=$before.extent }
    if ($layout -cne $before.extent) { throw 'Viewport changed across legs' }
    [DtdCpuWindow]::SetPlayState($h,$true)
    Start-Sleep -Milliseconds 450
    if (![DtdCpuWindow]::PlayState($h) -or ![CoverageWindow]::VisibleOwned($h,$editorId)) { throw 'Playback/visibility not confirmed' }
    $p.Refresh();$q0=[Diagnostics.Stopwatch]::GetTimestamp();$c0=$p.TotalProcessorTime.TotalSeconds
    for($observer=1;$observer -le 6;$observer++) {
      Start-Sleep -Milliseconds 1500
      if(![CoverageWindow]::VisibleOwned($h,$editorId)) { throw 'Owned foreground lost during measurement' }
    }
    $p.Refresh();$c1=$p.TotalProcessorTime.TotalSeconds;$q1=[Diagnostics.Stopwatch]::GetTimestamp()
    if ($p.HasExited -or ![DtdCpuWindow]::PlayState($h) -or [DtdCpuWindow]::EditorThread($h,$editorId) -ne $tid) { throw 'Playback identity or state changed' }
    $after=Get-CoverageView $h $editorId '' { [DtdCpuWindow]::SetPlayState($h,$false) }
    Start-Sleep -Milliseconds 350
    $frame=[CoverageWindow]::Frame($h)
    $wall=($q1-$q0)/[Diagnostics.Stopwatch]::Frequency
    if ($wall -lt 8.5 -or $wall -gt 10.5 -or $frame -lt 150 -or $frame -gt 420 -or [DtdCpuWindow]::PlayState($h) -or $after.layout -cne $before.layout -or ($after.x-$before.x) -lt 4.0 -or [Math]::Abs($after.hits-$before.hits)/[Math]::Max($after.hits,$before.hits) -gt 0.05 -or $c1 -le $c0) { throw 'Motion, playback range, coverage stability or CPU timing unqualified' }
    if ([OwnedShadowGuard]::MenuOn($h,$editorId) -ne $wantShadow -or [DtdCpuWindow]::MenuChecked($h,40006,40020)) { throw 'Synthetic shadow/MME configuration changed' }
    [OwnedShadowGuard]::RequireModeOne($h,$editorId)
    $rows+=@{leg=$leg; fixture_materials=1; self_shadow_on=[bool]$wantShadow; mode_one_before_and_after=$true; mme_off=$true; start_frame=0; wall_ticks=[long]($q1-$q0); qpc_hz=[long][Diagnostics.Stopwatch]::Frequency; cpu_ticks_100ns=[long][Math]::Round(($c1-$c0)*1e7); viewport_extent=$before.extent; motion_px=[Math]::Round([Math]::Abs($after.x-$before.x),3); stopped_frame=$frame; cpu_cores=[Math]::Round(($c1-$c0)/$wall,4)}
  } finally {
    if($p){ try {if(!$p.HasExited){$p.Kill($true);$null=$p.WaitForExit(5000)}}finally{$p.Dispose()} }
  }
}
foreach($name in $fixed.Keys){if((Get-FileHash -LiteralPath (Join-Path $fixtures $name) -Algorithm SHA256).Hash -ine $fixed[$name]){throw 'Fixture mutated'}}
$rgb=python (Join-Path $publicMaterials 'check_rgb_parity.py') @stills | ConvertFrom-Json
if ($null -eq $rgb -or $rgb.schema -cne 'DTD-public-opaque-128-split-rgb/1' -or
    $rgb.fullViewportRgbEquality -isnot [bool] -or !$rgb.fullViewportRgbEquality -or
    ($rgb.dimensions -join ',') -cne $layout -or $rgb.positiveFarF0Pixels -lt 1000) {
    throw 'Exact full-viewport owned F0 RGB equivalence absent'
}
$drift=[Math]::Abs($rows[0].cpu_cores-$rows[2].cpu_cores)/[Math]::Max($rows[0].cpu_cores,$rows[2].cpu_cores)
$cores=@(foreach($row in $rows){($row.cpu_ticks_100ns/1e7)/($row.wall_ticks/$row.qpc_hz)})
$aDiff=[Math]::Abs($cores[0]-$cores[2])
$margin=[Math]::Max(0.10,2*$aDiff)
$aLo=[Math]::Min($cores[0],$cores[2]);$aHi=[Math]::Max($cores[0],$cores[2])
$verdict=if($aDiff/$aHi -gt 0.10){'no_go_drift'}elseif($cores[1]-$aHi -ge $margin){'shadow_on_higher_preliminary'}elseif($aLo-$cores[1] -ge $margin){'shadow_on_lower_preliminary'}else{'inconclusive_within_margin'}
@{scope='public_synthetic_builtin_shadow_configuration_aggregate';displayed_fps_measured=$false;physical_gpu_proven=$false;present_api_measured=$false;device_draw_calls_measured=$false;fixture_triangles=32258;editor_sha256=$editorDigest;companion_sha256=$companionDigest;rgb=$rgb;arms=$rows;cpu_a_a_spread=$drift;min_envelope_separation_cores=$margin;verdict=$verdict}|ConvertTo-Json -Depth 9 -Compress
