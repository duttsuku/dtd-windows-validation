#Requires -Version 7.2
# Held isolated-stock validation launcher. Never use outside the exact hosted case.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ExpectedRunId,
    [Parameter(Mandatory)][uint32]$ExpectedRunAttempt,
    [Parameter(Mandatory)][string]$ExpectedHead,
    [Parameter(Mandatory)][string]$ExpectedJob,
    [Parameter(Mandatory)][string]$RuntimeRoot,
    [Parameter(Mandatory)][string]$RuntimeManifest,
    [Parameter(Mandatory)][string]$RuntimeManifestSha256,
    [Parameter(Mandatory)][string]$ExpectedPeSha256,
    [Parameter(Mandatory)][string]$FixtureDirectory,
    [Parameter(Mandatory)][string]$OwnerHelpers,
    [Parameter(Mandatory)][string]$Normalizer,
    [Parameter(Mandatory)][string]$NormalizerSha256,
    [Parameter(Mandatory)][string]$ExpectedAdapterInventorySha256,
    [Parameter(Mandatory)][string]$SummaryPath,
    [ValidateRange(0,1200)][int]$ViewportWidth=0,
    [ValidateRange(0,900)][int]$ViewportHeight=0,
    [ValidateSet(1,2)][int]$RawBranch=1
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 3.0
$phase='preflight'
$stage=$null
$ok=$false
$published=$false
$script:pacingCheckpoint='preflight'
$script:pacingGuard='none'
$script:pacingFailure=$null
function Normalize-PacingFailure([System.Management.Automation.ErrorRecord]$record) {
 $node=$record.Exception
 $kind='unknown'
 $guard=$script:pacingGuard
 for($depth=0;$depth -lt 8 -and $null -ne $node;$depth++) {
   $kind=switch -CaseSensitive ($node.GetType().Name) {
     'RuntimeException' {'powershell';break}
     'MethodInvocationException' {'invocation';break}
     'PropertyNotFoundException' {'property';break}
     'ParameterBindingException' {'binding';break}
     'ParameterBindingValidationException' {'binding';break}
     'InvalidOperationException' {'operation';break}
     'Win32Exception' {'win32';break}
     'IOException' {'io';break}
     'UnauthorizedAccessException' {'access';break}
     'ExternalException' {'external';break}
     'ArgumentException' {'argument';break}
     'ArgumentOutOfRangeException' {'argument';break}
     'TimeoutException' {'timeout';break}
     default {'unknown'}
   }
   switch -CaseSensitive -Exact ($node.Message) {
     'owned_pacing_wait_timeout' {$guard='wait-timeout';break}
     'unexpected_owned_motion_modal' {$guard='unexpected-motion-modal';break}
     'paced_size_identity' {$guard='size-owner-identity';break}
     'paced_size_foreground' {$guard='size-foreground-or-zoomed';break}
     'paced_size_workarea_query' {$guard='size-monitor-workarea-query';break}
     'paced_size_workarea_fit' {$guard='size-workarea-fit';break}
     'paced_size_setwindowpos' {$guard='size-os-setwindowpos';break}
     'paced_size_placement' {$guard='size-post-placement';break}
     'paced_size_post_foreground' {$guard='size-post-foreground';break}
     'paced_size_client_fit' {$guard='size-client-fit';break}
     'paced_control_timeout' {$guard='control-timeout';break}
     'paced_control_readback' {$guard='control-readback';break}
     'paced_control_echo' {$guard='control-echo';break}
     'paced_control_owner' {$guard='control-owner';break}
     'paced_editor_owner' {$guard='editor-owner';break}
     'paced_model_count' {$guard='model-count';break}
     'paced_model_label' {$guard='model-label';break}
     'paced_model_selection' {$guard='model-selection';break}
     'paced_model_select' {$guard='model-select';break}
     'paced_seek_readback' {$guard='seek-readback';break}
     'paced_loop_state' {$guard='loop-state';break}
     'paced_viewport_client' {$guard='viewport-client';break}
     'paced_viewport_mismatch' {$guard='viewport-anchors';break}
     'paced_viewport_anchor' {$guard='viewport-child';break}
     'paced_viewport_coords' {$guard='viewport-coordinates';break}
     'The native filename input rejected WM_SETTEXT.' {$guard='motion-filename-write';break}
     'The native filename input did not echo the fixture path.' {$guard='motion-filename-echo';break}
     'Could not confirm the native motion picker.' {$guard='motion-confirm';break}
     'The owned model picker filename field was not set.' {$guard='model-filename-write';break}
     'The owned model picker did not echo the fixture path.' {$guard='model-filename-echo';break}
     'The owned model picker could not accept the fixture.' {$guard='model-confirm';break}
   }
   $node=$node.InnerException
 }
 return [pscustomobject]@{checkpoint=$script:pacingCheckpoint;kind=$kind;guard=$guard}
}
$utf8=[Text.UTF8Encoding]::new($false)
$expectedRepo='duttsuku/dtd-windows-validation'
$fixtureHashes=@{
 'small.pmx'='8cbb4ba16a30527bbd2d6610e6b77c2e52aae96022b090600fb751947959a759'
 'deep.pmx'='a19bcb5f9531c38648d924e6c7289a505cae855846d77cebbc9b6183f4911e02'
 'motion.vmd'='eb857d6339617b2da1d4a02010aee76d53f59c9251c873a93967c7169832a8c1'
}
$helperHashes=[ordered]@{
 'DtdPublicWindow.multi.cs'='14a4110c22d6f26415da3fa7021dc1d88d8c1d7b4cda64a2ab11a3b5f8bbf39a'
 'DtdCpuWindow.owned-vmd.cs'='1f9d774152993fcb15628323bf441da74916224f815a94b9b3e56c244fdeb871'
 'DtdMultiVmdUi.Frame41.cs'='02531bf930ed2ba0e9aecd067088b21c2b8d6b7321ee9d710166228c2d20c7dd'
}
function Require([bool]$condition,[string]$tag='condition') {
 if(!$condition){$script:pacingGuard=$tag;throw 'owned_pacing_guard'}
}
function RealPath([string]$p) { return [IO.Path]::GetFullPath($p) }
function IsBelow([string]$path,[string]$root) {
 return $path.StartsWith($root.TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase)
}
function FileSha([string]$file) {
 $p=Get-Item -LiteralPath $file
 Require (!$p.PSIsContainer -and ($p.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0)
 return (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant()
}
function HashText([string]$s) {
 return [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($utf8.GetBytes($s))).ToLowerInvariant()
}
function RequireNoReparse([string]$path,[string]$limit) {
 $p=RealPath $path
 $end=RealPath $limit
 Require ((IsBelow $p $end) -or $p -eq $end)
 while($true) {
  if(Test-Path -LiteralPath $p) {
   $item=Get-Item -LiteralPath $p -Force
   Require (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0)
  }
  if($p.Equals($end,[StringComparison]::OrdinalIgnoreCase)){break}
  $p=[IO.Path]::GetDirectoryName($p)
  Require (![string]::IsNullOrEmpty($p))
 }
}
function TimeNow { return [Diagnostics.Stopwatch]::GetTimestamp() }
function AdapterInventory {
 $rows=@(Get-CimInstance -ClassName Win32_VideoController |
          ForEach-Object {"$($_.PNPDeviceID)|$($_.Name)|$($_.DriverVersion)"} | Sort-Object -CaseSensitive)
 Require ($rows.Count -ge 1)
 return (HashText ($rows -join "`n"))
}
function Assert-Alive([Diagnostics.Process]$p,[long]$birth) {
 $p.Refresh()
 Require (!$p.HasExited -and $p.StartTime.ToFileTimeUtc() -eq $birth)
}
function Wait-Until([int]$ms,[scriptblock]$check) {
 $timer=[Diagnostics.Stopwatch]::StartNew()
 do {
  if(& $check){return}
  Start-Sleep -Milliseconds 30
 } while($timer.ElapsedMilliseconds -lt $ms)
 throw 'owned_pacing_wait_timeout'
}
function Check-Editor([Diagnostics.Process]$p,[long]$birth,[IntPtr]$hwnd,[uint32]$ownerPid,[uint32]$tid) {
 Assert-Alive $p $birth
 Require (([DtdPublicWindow]::FindEditor($ownerPid) -eq $hwnd) -and [DtdOwnedPaceUi]::Foreground($hwnd,$ownerPid,$tid) -and
          [DtdOwnedPaceUi]::OwnedDialogs($hwnd,$ownerPid,$tid) -eq 0)
}
function Invoke-OwnedPicker([Diagnostics.Process]$p,[long]$birth,[IntPtr]$hwnd,[uint32]$ownerPid,[uint32]$tid,[string]$path,[bool]$isModel) {
 Check-Editor $p $birth $hwnd $ownerPid $tid
 if($isModel){Require ([DtdPublicWindow]::OpenModelPicker($hwnd,$ownerPid))}
 else {[DtdCpuWindow]::OpenMotionPicker($hwnd)}
 $pickerBox=[pscustomobject]@{handle=[IntPtr]::Zero; confirmed=$false}
 Wait-Until 7000 {
   Assert-Alive $p $birth
   $h=if($isModel){[DtdPublicWindow]::FindModelPicker($hwnd,$ownerPid)}else{[DtdCpuWindow]::FindMotionPicker($hwnd,$ownerPid)}
   if($h -eq [IntPtr]::Zero){return $false}
   Require ([DtdOwnedPaceUi]::Picker($h,$hwnd,$ownerPid,$tid)) 'picker-owner-first'
   $pickerBox.handle=$h
   return $true
 }
 $picker=$pickerBox.handle
 $script:pacingCheckpoint=if($isModel){'model-filename'}else{'motion-filename'}
 # Allow Explorer's known asynchronous filename Edit creation, not repeated submissions.
 Start-Sleep -Milliseconds 450
 Require ([DtdOwnedPaceUi]::Picker($picker,$hwnd,$ownerPid,$tid)) 'picker-owner-ready'
 if($isModel){[DtdPublicWindow]::SubmitModelPicker($hwnd,$ownerPid,$picker,$path)}
 else {[DtdCpuWindow]::SubmitMotionPicker($hwnd,$ownerPid,$picker,$path)}
 $script:pacingCheckpoint=if($isModel){'model-confirmation'}else{'motion-confirmation'}
 Wait-Until 15000 {
   Assert-Alive $p $birth
   $h=if($isModel){[DtdPublicWindow]::FindModelPicker($hwnd,$ownerPid)}else{[DtdCpuWindow]::FindMotionPicker($hwnd,$ownerPid)}
   if($h -ne [IntPtr]::Zero){Require ($h -eq $picker);return $false}
   $n=[DtdOwnedPaceUi]::OwnedDialogs($hwnd,$ownerPid,$tid)
   Require ($n -le 1)
   if($n -eq 1) {
      if(!$isModel){throw 'unexpected_owned_motion_modal'}
      if(!$pickerBox.confirmed -and [DtdPublicWindow]::ConfirmFixtureDialog($ownerPid,'Owned pacing grid')){
           $pickerBox.confirmed=$true
      }
      return $false
   }
   return (!$isModel -or $pickerBox.confirmed) -and [DtdOwnedPaceUi]::Foreground($hwnd,$ownerPid,$tid)
 }
 Check-Editor $p $birth $hwnd $ownerPid $tid
}
function Read-VisualGuard([Diagnostics.Process]$p,[long]$birth,[IntPtr]$hwnd,[uint32]$ownerPid,[uint32]$tid) {
 # In memory only, fixed central area of confirmed isolated runner client.
 Check-Editor $p $birth $hwnd $ownerPid $tid
 $r=[DtdPublicWindow+R]::new()
 $pt=[DtdPublicWindow+P]::new()
 Require ([DtdPublicWindow]::GetClientRect($hwnd,[ref]$r) -and [DtdPublicWindow]::ClientToScreen($hwnd,[ref]$pt))
 $w=$r.Right-$r.Left;$h=$r.Bottom-$r.Top
 Require ($w -ge 760 -and $h -ge 540 -and $pt.X -ge 0 -and $pt.Y -ge 0)
 $left=$pt.X+[int]($w*0.29);$top=$pt.Y+[int]($h*0.18)
 $capture=[Drawing.Size]::new([int]($w*0.60),[int]($h*0.49))
 $bitmap=[Drawing.Bitmap]::new($capture.Width,$capture.Height)
 try {
  $graphics=[Drawing.Graphics]::FromImage($bitmap)
  try {$graphics.CopyFromScreen($left,$top,0,0,$capture)} finally {$graphics.Dispose()}
  $count=0;$samples=0;$sumX=0L
  for($y=0;$y -lt $capture.Height;$y+=3) {
   for($x=0;$x -lt $capture.Width;$x+=3) {
    $c=$bitmap.GetPixel($x,$y)
    $samples++
    if($c.G -ge 70 -and ([int]$c.G-$c.R) -ge 28 -and ([int]$c.G-$c.B) -ge 16) {
      $count++;$sumX+=$x
    }
   }
  }
 } finally {$bitmap.Dispose()}
 Require ($count -ge 80 -and $count*100 -lt $samples*62) 'visual-palette'
 Check-Editor $p $birth $hwnd $ownerPid $tid
 return [ordered]@{hits=$count; centroid_x_milli=[long][Math]::Round(1000.0*$sumX/$count);
                   client_width=$w; client_height=$h; x=$pt.X; y=$pt.Y}
}
function Install-ArmRuntime([string]$dest) {
 $null=New-Item -ItemType Directory -Path $dest
 foreach($entry in $script:runtimeEntries){
   $relative=[string]$entry.path
   $from=Join-Path $script:RuntimeRoot $relative
   $to=Join-Path $dest $relative
   Require ((FileSha $from) -ceq $entry.sha256)
   $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($to))
   [IO.File]::Copy($from,$to,$false)
   Require ((FileSha $to) -ceq $entry.sha256)
 }
}
function Invoke-Case([int]$ordinal,[string]$role,[string]$mode) {
 $folder=('arm-{0:00}' -f $ordinal)
 $dir=Join-Path $script:stage $folder
 $script:pacingCheckpoint='create-arm-directory'
 $null=New-Item -Path $dir -ItemType Directory
 $app=$null;$birth=0L
 try {
   $script:pacingCheckpoint='adapter-inventory'
   Require ((AdapterInventory) -ceq $script:ExpectedAdapterInventorySha256)
   $runtime=Join-Path $dir 'bin'
   $script:pacingCheckpoint='runtime-copy'
   Install-ArmRuntime $runtime
   $script:pacingCheckpoint='case-asset-hashes'
   $exe=Join-Path $runtime 'MikuDanceStudio.exe'
   $pmx=Join-Path $dir ($role+'.pmx')
   $vmd=Join-Path $dir 'motion.vmd'
   $common=Join-Path $dir 'common.csv'
   $v2=Join-Path $dir 'v2.csv'
   Require ($pmx.Length -lt 240 -and $vmd.Length -lt 240 -and
            (FileSha $exe) -ceq $script:ExpectedPeSha256)
   foreach($path in @($pmx,$vmd)) {
    $leaf=[IO.Path]::GetFileName($path)
    [IO.File]::Copy((Join-Path $script:FixtureDirectory $leaf),$path,$false)
    Require ((FileSha $path) -ceq $script:fixtureHashes[$leaf])
   }
   $script:pacingCheckpoint='process-setup'
   $startInfo=[Diagnostics.ProcessStartInfo]::new($exe)
   $startInfo.UseShellExecute=$false
   $startInfo.WorkingDirectory=$runtime
   $startInfo.RedirectStandardOutput=$true;$startInfo.RedirectStandardError=$true
   foreach($name in @($startInfo.Environment.Keys)) {
     if($name -match '\A(?:DTD_|MIKUDANCESTUDIO_|MME_|MMEFFECT_)'){$null=$startInfo.Environment.Remove($name)}
   }
   $startInfo.Environment['DTD_PACING_COMMON_TAPE']=$common
   $startInfo.Environment['DTD_PACING_COMMON_MODEL']=$pmx
   $startInfo.Environment['DTD_PACING_COMMON_ROLE']=$role
   if($mode -ceq 'on'){$startInfo.Environment['DTD_PACING_TAPE']=$v2}
   $script:pacingCheckpoint='process-start'
   $app=[Diagnostics.Process]::Start($startInfo)
   Require ($null -ne $app)
   # Drain to the null stream; no child output is retained/emitted.
   $script:pacingCheckpoint='process-streams'
   $drain1=$app.StandardOutput.BaseStream.CopyToAsync([IO.Stream]::Null)
   $drain2=$app.StandardError.BaseStream.CopyToAsync([IO.Stream]::Null)
   $pidOwned=[uint32]$app.Id
   $script:pacingCheckpoint='read-process-birth'
   $birth=$app.StartTime.ToFileTimeUtc()
   $ident=[pscustomobject]@{hwnd=[IntPtr]::Zero; tid=[uint32]0; audio=$false}
   $script:pacingCheckpoint='wait-unique-editor'
   Wait-Until 14000 {
     Assert-Alive $app $birth
     $h=[DtdPublicWindow]::FindEditor($pidOwned)
     if($h -eq [IntPtr]::Zero){return $false}
     $actual=[DtdOwnedPaceUi]::UniqueEditorThread($h,$pidOwned)
     if([DtdOwnedPaceUi]::OwnedDialogs($h,$pidOwned,$actual) -ne 0) {
       if(!$ident.audio -and [DtdOwnedPaceUi]::OwnedDialogs($h,$pidOwned,$actual) -eq 1) {
          $ident.audio=[DtdPublicWindow]::AcknowledgeNoAudio($pidOwned)
       }
       return $false
     }
     if($actual -eq 0){return $false}
     $ident.hwnd=$h;$ident.tid=$actual
     return $true
   }
   $script:pacingCheckpoint='check-safe-image'
   $hwnd=$ident.hwnd;$tid=$ident.tid
   Require ([DtdOwnedPaceUi]::ExactProcessImage($app.SafeHandle,$pidOwned,$birth,$exe)) 'start-process-image-generation'
   $script:pacingCheckpoint='restore-foreground'
   $null=[DtdPublicWindow]::ShowWindowAsync($hwnd,9)
   $null=[DtdPublicWindow]::SetForegroundWindow($hwnd)
   Wait-Until 3500 {return [DtdOwnedPaceUi]::Foreground($hwnd,$pidOwned,$tid)}
   $script:pacingCheckpoint='set-fixed-size'
   [DtdOwnedPaceUi]::SetSize($hwnd,$pidOwned,$tid)
   $script:pacingCheckpoint='wait-normal-menu'
   Wait-Until 5000 {
     Check-Editor $app $birth $hwnd $pidOwned $tid
     $s=[DtdPublicWindow]::PoseMenuState($hwnd,$pidOwned)
     return $s -cin @('ready','mme-checked')
   }
   $script:pacingCheckpoint='stock-mme-off'
   if([DtdPublicWindow]::PoseMenuState($hwnd,$pidOwned) -ceq 'mme-checked'){
     [DtdCpuWindow]::ToggleMme($hwnd)
   }
   Wait-Until 4500 {return [DtdPublicWindow]::PoseMenuState($hwnd,$pidOwned) -ceq 'ready'}
   $script:pacingCheckpoint='assert-initial-stopped'
   Require (![DtdCpuWindow]::PlayState($hwnd))
   $script:pacingCheckpoint='model-picker'
   Invoke-OwnedPicker $app $birth $hwnd $pidOwned $tid $pmx $true
   $script:pacingCheckpoint='select-only-model'
   [DtdOwnedPaceUi]::Model($hwnd,$pidOwned,$tid,$true)
   $script:pacingCheckpoint='motion-picker'
   Invoke-OwnedPicker $app $birth $hwnd $pidOwned $tid $vmd $false
   [DtdOwnedPaceUi]::Model($hwnd,$pidOwned,$tid,$false)
   Require ([DtdPublicWindow]::PoseMenuState($hwnd,$pidOwned) -ceq 'ready')
   [DtdOwnedPaceUi]::SeekOutsideMeasurement($hwnd,$pidOwned,$tid,0)
   Start-Sleep -Milliseconds 450
   $script:pacingCheckpoint='visual-zero'
   $visualA=Read-VisualGuard $app $birth $hwnd $pidOwned $tid
   [DtdOwnedPaceUi]::SeekOutsideMeasurement($hwnd,$pidOwned,$tid,1350)
   Start-Sleep -Milliseconds 450
   $script:pacingCheckpoint='visual-moving'
   $visualB=Read-VisualGuard $app $birth $hwnd $pidOwned $tid
   [DtdOwnedPaceUi]::SeekOutsideMeasurement($hwnd,$pidOwned,$tid,0)
   Start-Sleep -Milliseconds 450
   $script:pacingCheckpoint='visual-reset'
   $visualUndo=Read-VisualGuard $app $birth $hwnd $pidOwned $tid
   foreach($key in 'client_width','client_height','x','y'){
     Require ($visualA[$key] -eq $visualB[$key] -and $visualA[$key] -eq $visualUndo[$key])
   }
   Require ([Math]::Abs($visualA.centroid_x_milli-$visualB.centroid_x_milli) -ge 1800 -and
            [Math]::Abs($visualA.centroid_x_milli-$visualUndo.centroid_x_milli) -le 650)
   $script:pacingCheckpoint='range-loop'
   [DtdOwnedPaceUi]::Range($hwnd,$pidOwned,$tid)
   # This is an independent UI/tree layout declaration made before Play.
   # Never derive width/height by inspecting arm CSV or its metrics.
   $script:pacingCheckpoint='declare-viewport'
   $viewport=[DtdOwnedPaceUi]::DeclareViewport($hwnd,$pidOwned,$tid)
   if($script:ViewportWidth -ne 0) {
     Require ($viewport.Width -eq $script:ViewportWidth -and $viewport.Height -eq $script:ViewportHeight)
   }
   Require (![DtdCpuWindow]::PlayState($hwnd))
   $script:pacingCheckpoint='ordinary-play'
   $playPost=TimeNow
   [DtdCpuWindow]::SetPlayState($hwnd,$true)
   Wait-Until 4000 {
     Assert-Alive $app $birth
     return ([DtdCpuWindow]::PlayState($hwnd) -and [DtdOwnedPaceUi]::PlayingControls($hwnd,$pidOwned,$tid))
   }
   $script:pacingCheckpoint='silent-playback'
   $quietBegin=TimeNow
   Start-Sleep -Milliseconds 42000
   # No target UI messages, screenshot, hardware or file polling during this block.
   $script:pacingCheckpoint='ordinary-stop'
   $quietEnd=TimeNow
   Check-Editor $app $birth $hwnd $pidOwned $tid
   Require ([DtdCpuWindow]::PlayState($hwnd) -and [DtdOwnedPaceUi]::PlayingControls($hwnd,$pidOwned,$tid))
   $stopPost=TimeNow
   [DtdCpuWindow]::SetPlayState($hwnd,$false)
   Wait-Until 4500 {
     Check-Editor $app $birth $hwnd $pidOwned $tid
     return (![DtdCpuWindow]::PlayState($hwnd) -and ![DtdOwnedPaceUi]::PlayingControls($hwnd,$pidOwned,$tid))
   }
   [DtdOwnedPaceUi]::Model($hwnd,$pidOwned,$tid,$false)
   $vpAfter=[DtdOwnedPaceUi]::DeclareViewport($hwnd,$pidOwned,$tid)
   Require ($vpAfter.Width -eq $viewport.Width -and $vpAfter.Height -eq $viewport.Height -and
            $vpAfter.Left -eq $viewport.Left -and $vpAfter.Top -eq $viewport.Top)
   Require ([DtdOwnedPaceUi]::ExactProcessImage($app.SafeHandle,$pidOwned,$birth,$exe))
   Require ([DtdPublicWindow]::PoseMenuState($hwnd,$pidOwned) -ceq 'ready')
   $script:pacingCheckpoint='normal-close'
   Require ([DtdPublicWindow]::PostPoseClose($hwnd,$pidOwned))
   $quit=[pscustomobject]@{confirmed=$false}
   Wait-Until 12000 {
     $app.Refresh()
     if($app.HasExited){return $true}
     Assert-Alive $app $birth
     $mods=[DtdOwnedPaceUi]::OwnedDialogs($hwnd,$pidOwned,$tid)
     Require ($mods -le 1)
     if($mods -eq 1 -and !$quit.confirmed) {
       $quit.confirmed=[DtdPublicWindow]::ConfirmOwnedPoseQuit($hwnd,$pidOwned)
     }
     return $false
   }
   $script:pacingCheckpoint='closed-process-proof'
   Require ($app.ExitCode -eq 0 -and $drain1.Wait(1500) -and $drain2.Wait(1500))
   Require ((FileSha $exe) -ceq $script:ExpectedPeSha256 -and
            (FileSha $pmx) -ceq $script:fixtureHashes[[IO.Path]::GetFileName($pmx)] -and
            (FileSha $vmd) -ceq $script:fixtureHashes['motion.vmd'] -and
            (AdapterInventory) -ceq $script:ExpectedAdapterInventorySha256)
   $script:pacingCheckpoint='tape-presence'
   Require ((Test-Path -LiteralPath $common -PathType Leaf) -and
            ((Test-Path -LiteralPath $v2 -PathType Leaf) -eq ($mode -ceq 'on')) -and
            @(Get-ChildItem -LiteralPath $dir -File -Filter '*.emm').Count -eq 0)
   foreach($f in @($common,$v2)) {
     if(Test-Path -LiteralPath $f) {Require ((Get-Item -LiteralPath $f).Length -ge 80 -and (Get-Item -LiteralPath $f).Length -lt 12000000)}
   }
   return [ordered]@{
     ordinal=$ordinal;folder=$folder;role=$role;mode=$mode;pid=$pidOwned;ui_tid=$tid;birth_filetime=$birth;
     hwnd=$hwnd.ToInt64();width=$viewport.Width;height=$viewport.Height;raw_branch=$script:RawBranch;
     normal_exit=$true;pe_sha256=$script:ExpectedPeSha256;pmx_sha256=$script:fixtureHashes[[IO.Path]::GetFileName($pmx)];
     motion_sha256=$script:fixtureHashes['motion.vmd'];owned_asset_hashes_verified=$true;ordinary_single_play=$true;
     forced_kill=$false;play_post_qpc=$playPost;quiet_begin_qpc=$quietBegin;quiet_end_qpc=$quietEnd;stop_post_qpc=$stopPost;
     viewport_guard=[ordered]@{pose0=$visualA;pose1350=$visualB;reset0=$visualUndo;
       audit='pinned-stock-client-subcontrols-v1';sidebar=$viewport.Sidebar;left=$viewport.Left;top=$viewport.Top;
       right=$viewport.Right;bottom=$viewport.Bottom};visual_verified=$true
   }
 } finally {
   if($null -ne $app){
     try {
       $app.Refresh()
       if(!$app.HasExited -and ($birth -eq 0 -or $app.StartTime.ToFileTimeUtc() -eq $birth)){
         $app.Kill($true);$null=$app.WaitForExit(4000)
       }
     } finally {$app.Dispose()}
   }
 }
}
try {
 Require ($IsWindows -and [Environment]::Is64BitProcess -and $env:GITHUB_ACTIONS -ceq 'true' -and
          $env:RUNNER_ENVIRONMENT -ceq 'github-hosted' -and $env:GITHUB_REPOSITORY -ceq $expectedRepo -and
          $env:RUNNER_OS -ceq 'Windows' -and $env:GITHUB_RUN_ID -ceq $ExpectedRunId -and
          $env:GITHUB_RUN_ATTEMPT -ceq ([string]$ExpectedRunAttempt) -and $env:GITHUB_SHA -ceq $ExpectedHead -and
          $env:GITHUB_JOB -ceq $ExpectedJob -and $ExpectedHead -cmatch '\A[0-9a-f]{40}\z' -and
          $ExpectedRunId -cmatch '\A[0-9]+\z' -and $ExpectedJob -cmatch '\A[A-Za-z0-9_-]+\z')
 Require (($ViewportWidth -eq 0 -and $ViewportHeight -eq 0) -or
          ($ViewportWidth -ge 300 -and $ViewportHeight -ge 250))
 foreach($hash in @($RuntimeManifestSha256,$ExpectedPeSha256,$NormalizerSha256,$ExpectedAdapterInventorySha256)){
    Require ($hash -cmatch '\A[0-9a-f]{64}\z')
 }
 $temp=RealPath $env:RUNNER_TEMP
 $workspace=RealPath $env:GITHUB_WORKSPACE
 $RuntimeRoot=RealPath $RuntimeRoot; $RuntimeManifest=RealPath $RuntimeManifest
 $FixtureDirectory=RealPath $FixtureDirectory; $OwnerHelpers=RealPath $OwnerHelpers
 $Normalizer=RealPath $Normalizer; $SummaryPath=RealPath $SummaryPath
 foreach($owned in @($RuntimeRoot,$RuntimeManifest,$FixtureDirectory,$SummaryPath)){
   Require (IsBelow $owned $temp);RequireNoReparse $owned $temp
 }
 foreach($tools in @($OwnerHelpers,$Normalizer)){
   Require ((IsBelow $tools $workspace) -or (IsBelow $tools $temp))
   $toolRoot=if(IsBelow $tools $workspace){$workspace}else{$temp}
   RequireNoReparse $tools $toolRoot
 }
 Require (![IO.File]::Exists($SummaryPath) -and [IO.Directory]::Exists([IO.Path]::GetDirectoryName($SummaryPath)) -and
          [IO.Path]::GetExtension($SummaryPath) -ceq '.json')
 Require ((FileSha $RuntimeManifest) -ceq $RuntimeManifestSha256 -and (FileSha $Normalizer) -ceq $NormalizerSha256 -and
          (AdapterInventory) -ceq $ExpectedAdapterInventorySha256)
 $manifest=Get-Content -LiteralPath $RuntimeManifest -Raw | ConvertFrom-Json
 $runtimeEntries=@($manifest.files)
 Require ($manifest.schema -ceq 'DTD-owned-runtime/1' -and $runtimeEntries.Count -gt 0 -and $runtimeEntries.Count -le 2000)
 $paths=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
 $peEntry=$false
 foreach($entry in $runtimeEntries) {
   $rel=[string]$entry.path
   Require ($rel -cmatch '\A[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)*\z' -and $rel.Length -le 140 -and
            $entry.sha256 -cmatch '\A[0-9a-f]{64}\z' -and $paths.Add($rel))
   foreach($component in $rel.Split('/')) {Require ($component -notin @('.','..') -and !$component.EndsWith('.'))}
   $full=Join-Path $RuntimeRoot $rel
   RequireNoReparse $full $RuntimeRoot
   if($rel -ceq 'MikuDanceStudio.exe') {
      Require ($entry.sha256 -ceq $ExpectedPeSha256);$peEntry=$true
   }
   # No preference blobs, session/project files, source PMX/VMD or sidecars in the runtime closure.
   Require ([IO.Path]::GetExtension($rel) -notin @('.pmx','.pmd','.vmd','.pmm','.emm','.ini','.cfg','.avi','.wav'))
 }
 Require ($peEntry -and [Diagnostics.Stopwatch]::IsHighResolution)
 foreach($name in $fixtureHashes.Keys) {
    $f=Join-Path $FixtureDirectory $name;RequireNoReparse $f $FixtureDirectory
    Require ((FileSha $f) -ceq $fixtureHashes[$name])
 }
 foreach($name in $helperHashes.Keys) {
    $f=Join-Path $OwnerHelpers $name;RequireNoReparse $f $OwnerHelpers
    Require ((FileSha $f) -ceq $helperHashes[$name])
 }
 foreach($type in 'DtdPublicWindow','DtdCpuWindow','DtdMultiVmdUiFrame41','DtdOwnedPaceUi'){
     Require ($null -eq ($type -as [type]))
 }
 foreach($name in $helperHashes.Keys) {$null=Add-Type -Path (Join-Path $OwnerHelpers $name)}
 $ui=Join-Path $PSScriptRoot 'DtdOwnedPaceUi.cs'
 Require ((FileSha $ui) -ceq '15720a63f22dc33924cf36b34faa57ee020f3bb20317fad62170c344da3686f1')
 $null=Add-Type -Path $ui
 $null=Add-Type -AssemblyName System.Drawing
 $runnerDigest=HashText ("$expectedRepo|$ExpectedHead|$ExpectedRunId|$ExpectedRunAttempt|$ExpectedJob|$env:RUNNER_NAME|$env:COMPUTERNAME")
 $stage=Join-Path $temp ('dtd-pacing-'+[Guid]::NewGuid().ToString('N').Substring(0,12))
 $null=New-Item -ItemType Directory -Path $stage
 RequireNoReparse $stage $temp
 $arms=[Collections.Generic.List[object]]::new()
 for($i=1;$i -le 6;$i++){
   $role=if($i -le 3){'small'}else{'deep'}
   $mode=if($i -in 2,5){'on'}else{'off'}
   $phase=('arm-{0:00}' -f $i)
   $arms.Add((Invoke-Case $i $role $mode))
 }
 $phase='cross-arm-layout'
 $anchor=$arms[0].viewport_guard.pose0
 foreach($armRow in $arms) {
   foreach($key in 'client_width','client_height','x','y'){
     Require ($armRow.viewport_guard.pose0[$key] -eq $anchor[$key])
   }
   foreach($key in 'width','height'){Require ($armRow[$key] -eq $arms[0][$key])}
   foreach($key in 'left','top','right','bottom','sidebar'){
     Require ($armRow.viewport_guard[$key] -eq $arms[0].viewport_guard[$key])
   }
 }
 $phase='normalize'
 $script:pacingCheckpoint='normalized-aggregate'
 $receipt=[ordered]@{schema='DTD-stock-pacing-launcher/1';pe_sha256=$ExpectedPeSha256;
    runtime_manifest_sha256=$RuntimeManifestSha256;adapter_inventory_sha256=$ExpectedAdapterInventorySha256;
    runner_scope_sha256=$runnerDigest;launcher_qpc_hz=[Diagnostics.Stopwatch]::Frequency;arms=$arms.ToArray()}
 $receiptPath=Join-Path $stage 'receipt.json'
 [IO.File]::WriteAllText($receiptPath,($receipt | ConvertTo-Json -Depth 9),$utf8)
 $normalized=Join-Path $stage 'summary.json'
 Require ((FileSha $Normalizer) -ceq $NormalizerSha256)
 $python=(Get-Command python -CommandType Application | Select-Object -First 1).Source
 $normalInfo=[Diagnostics.ProcessStartInfo]::new($python)
 $normalInfo.UseShellExecute=$false
 $normalInfo.WorkingDirectory=$stage
 $normalInfo.RedirectStandardOutput=$true;$normalInfo.RedirectStandardError=$true
 foreach($a in @($Normalizer,'--staging',$stage,'--receipt',$receiptPath,'--output',$normalized)){
     $normalInfo.ArgumentList.Add($a)
 }
 $n=[Diagnostics.Process]::Start($normalInfo)
 try {
   $on=$n.StandardOutput.BaseStream.CopyToAsync([IO.Stream]::Null)
   $en=$n.StandardError.BaseStream.CopyToAsync([IO.Stream]::Null)
   if(!$n.WaitForExit(45000)){$n.Kill($true);$null=$n.WaitForExit(3000);throw 'owned_pacing_normalizer_timeout'}
   Require ($n.ExitCode -eq 0 -and $on.Wait(3000) -and $en.Wait(3000))
 } finally {$n.Dispose()}
 Require ((Test-Path -LiteralPath $normalized -PathType Leaf) -and
          (Get-Item -LiteralPath $normalized).Length -ge 20 -and (Get-Item -LiteralPath $normalized).Length -lt 200000)
 # Process success means only that the exact pinned normalizer sealed a report.
 # The outer campaign checks/report its typed status; no child streams or raw inputs pass through.
 $script:pacingCheckpoint='validate-aggregate-envelope'
 RequireNoReparse $normalized $stage
 $sealed=Get-Content -LiteralPath $normalized -Raw | ConvertFrom-Json -AsHashtable
 Require ($sealed -is [Collections.IDictionary]) 'aggregate-dictionary'
 $allowed=@('status','hosted_only','actual_display_fps','scheduler_wait_split',
            'reasons','arms','common_off_baselines')
 foreach($key in $sealed.Keys){Require ($key -cin $allowed) 'aggregate-fields'}
 foreach($key in @('status','hosted_only','actual_display_fps','scheduler_wait_split','reasons')){
   Require ($sealed.Contains($key)) 'aggregate-mandatory-fields'
 }
 $status=$sealed['status']
 Require ($status -is [string] -and $status -cin @('owned_stock_pacing_qpc_only_qualified',
          'owned_stock_pacing_common_baseline_only','owned_stock_pacing_not_qualified') -and
          $sealed['hosted_only'] -is [bool] -and $sealed['hosted_only'] -ceq $true -and
          $null -eq $sealed['actual_display_fps'] -and $null -eq $sealed['scheduler_wait_split']) 'aggregate-status'
 $reasons=$sealed['reasons']
 Require ($reasons -is [array] -and $reasons.Count -le 64) 'aggregate-reasons'
 foreach($reason in $reasons){
   Require ($reason -is [string] -and $reason -cmatch '\A[a-z][a-z0-9_:-]{0,95}\z') 'aggregate-reason-token'
 }
 $hasArms=$sealed.Contains('arms')
 $hasBaselines=$sealed.Contains('common_off_baselines')
 if($status -ceq 'owned_stock_pacing_qpc_only_qualified'){
   Require ($hasArms -and $sealed['arms'] -is [array] -and $sealed['arms'].Count -eq 6 -and
            $reasons.Count -eq 0) 'aggregate-qualified-shape'
 } elseif($status -ceq 'owned_stock_pacing_common_baseline_only'){
   Require (!$hasArms -and $hasBaselines -and $reasons.Count -gt 0) 'aggregate-baseline-shape'
 } else {
   Require (!$hasArms -and !$hasBaselines -and $reasons.Count -gt 0) 'aggregate-not-qualified-shape'
 }
 if($hasBaselines){
   $baselines=$sealed['common_off_baselines']
   Require (($baselines -is [array] -or $baselines -is [Collections.IDictionary]) -and
            $baselines.Count -gt 0 -and $baselines.Count -le 2) 'aggregate-baseline-count'
 }
 [IO.File]::Copy($normalized,$SummaryPath,$false)
 $published=$true
 $ok=$true
} catch {
 # Log only enumerated checkpoint, exception category, and recognized guard token.
 try {$script:pacingFailure=Normalize-PacingFailure $_} catch {}
 $ok=$false
} finally {
 if($null -ne $stage) {
   for($i=0;$i -lt 3 -and (Test-Path -LiteralPath $stage);$i++){
      try {Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction Stop} catch {Start-Sleep -Milliseconds 150}
   }
   if(Test-Path -LiteralPath $stage){$phase='cleanup';$ok=$false}
 }
 if(!$ok -and $published) {Remove-Item -LiteralPath $SummaryPath -Force -ErrorAction SilentlyContinue}
}
if(!$ok){
 if($null -ne $script:pacingFailure){
  Write-Host ('DTD_PACING_DIAG phase={0} checkpoint={1} type={2} guard={3}' -f $phase,$script:pacingFailure.checkpoint,$script:pacingFailure.kind,$script:pacingFailure.guard)
 }
 throw ('DTD_OWNED_PACING_REJECTED_'+$phase)
}
Write-Host 'DTD_OWNED_PACING_AGGREGATE_SAVED'
