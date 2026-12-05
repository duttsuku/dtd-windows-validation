# Exact tiny-fixture history adapter; not used by primary 12k load-only path.
function Invoke-DtdTinyVmdHistory {
 [CmdletBinding()]
 param([Parameter(Mandatory)][Diagnostics.Process]$Editor,
       [Parameter(Mandatory)][IntPtr]$Window,
       [Parameter(Mandatory)][string]$Motion,
       [switch]$VerifyUiRoot)
 $ErrorActionPreference='Stop'
 if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or
     $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or !$env:RUNNER_TEMP) {
    throw 'Tiny VMD UI proof requires hosted disposable Windows.'
 }
 try {
    if (!('DtdCpuWindow' -as [type])) {$null=Add-Type -Path (Join-Path $PSScriptRoot 'DtdCpuWindow.owned-vmd.cs')}
    if (!('DtdTinyVmdUi' -as [type])) {$null=Add-Type -Path (Join-Path $PSScriptRoot 'DtdTinyVmdUi.cs')}
    $it=Get-Item -LiteralPath $Motion -Force
    $tr=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd([IO.Path]::DirectorySeparatorChar)
    $needle=$tr+[IO.Path]::DirectorySeparatorChar
    if ($it -isnot [IO.FileInfo] -or $it.LinkType -or ($it.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0 -or
        $it.Name -cne 'vmd-fallback-tiny.vmd' -or $it.Length -ne 629 -or
        !$it.FullName.StartsWith($needle,[StringComparison]::OrdinalIgnoreCase)) {
         throw 'expected_regular_owned_tiny_fixture'
    }
    $dir=$it.Directory
    while ($dir -and !$dir.FullName.Equals($tr,[StringComparison]::OrdinalIgnoreCase)) {
        if ($dir.LinkType -or ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'unexpected_fixture_ancestor' }
        $dir=$dir.Parent
    }
    if (!$dir) { throw 'outside_runner_fixture_root' }
    $file=[IO.File]::Open($it.FullName,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try {
       $tagged='f50da2bd8b269775132dcfc33835d91a9044c3af7b2cca79964f67433b9ddbb4'
       function LockedHash {
          $file.Position=0;$sha=[Security.Cryptography.SHA256]::Create()
          try { return [Convert]::ToHexString($sha.ComputeHash($file)).ToLowerInvariant() }
          finally { $sha.Dispose() }
       }
       if ($file.Length -ne 629 -or (LockedHash) -cne $tagged) { throw 'tiny_fixture_digest_does_not_match' }
       $id=[uint32]$Editor.Id;$created=$Editor.StartTime.ToFileTimeUtc()
       $tid=[DtdCpuWindow]::EditorThread($Window,$id)
       $hz=[Diagnostics.Stopwatch]::Frequency

       function Verify-OwnedState {
          if ($Editor.HasExited -or $Editor.StartTime.ToFileTimeUtc() -ne $created) { throw 'editor_generation_changed' }
          [DtdTinyVmdUi]::VerifySelectedGrid($Window,$id,$tid)
          if (![DtdTinyVmdUi]::NoOwnedModal($Window,$id) -or [DtdCpuWindow]::PlayState($Window) -or
                [DtdCpuWindow]::MenuChecked($Window,299,0)) { throw 'expected_modal_free_normal_stopped_editor' }
       }
       function Assert-HistoryFlags([bool]$undo,[bool]$redo) {
          if ([DtdTinyVmdUi]::ButtonEnabled($Window,400) -ne $undo -or [DtdTinyVmdUi]::ButtonEnabled($Window,401) -ne $redo) {
              throw 'native_history_flags_do_not_match'
          }
       }
       function Read-ActualFrame {
          return [DtdTinyVmdUi]::EngineFrameEcho($Window,$id,$tid)
       }
       function Assert-Seek([int]$number) {
          Verify-OwnedState
          [DtdTinyVmdUi]::Seek($Window,$id,$tid,$number)
          if ([DtdTinyVmdUi]::CurrentFrame($Window) -ne $number -or (Read-ActualFrame) -ne $number) {
              throw 'actual_requested_seek_mismatch'
          }
       }
       function Read-ActionRow([int]$tag,[long]$q0,[int]$prev,[int]$next,[bool]$undo,[bool]$redo) {
          Verify-OwnedState
          $after=Read-ActualFrame
          if ($after -ne $next) { throw 'native_history_frame_does_not_match' }
          Assert-HistoryFlags $undo $redo
          $q1=[Diagnostics.Stopwatch]::GetTimestamp()
          if ($q1 -le $q0 -or ($q1-$q0) -gt 12*$hz) { throw 'ui_bracket_not_bounded' }
          return @{tag=$tag;begin=$q0;end=$q1;before_frame=$prev;after_frame=$after;
                   undo_enabled=$undo;redo_enabled=$redo;owned_model=$true;modal_free=$true}
       }
       function Do-Import([int]$tag,[int]$target) {
          Verify-OwnedState
          $before=Read-ActualFrame
          if ($before -ne $target) { throw 'tiny_import_offset_changed' }
          [DtdCpuWindow]::OpenMotionPicker($Window)
          $wait=[Diagnostics.Stopwatch]::StartNew()
          do {
             if ($Editor.HasExited) { throw 'editor_exited_before_owned_picker' }
             Start-Sleep -Milliseconds 25
             $pick=[DtdCpuWindow]::FindMotionPicker($Window,$id)
          } until ($pick -ne [IntPtr]::Zero -or $wait.ElapsedMilliseconds -gt 3000)
          if (![DtdTinyVmdUi]::PickerForeground($pick,$Window,$id)) { throw 'expected_owned_motion_picker_not_foreground' }
          $q0=[Diagnostics.Stopwatch]::GetTimestamp()
          [DtdCpuWindow]::SubmitMotionPicker($Window,$id,$pick,$it.FullName)
          $wait.Restart()
          do {
             if ($Editor.HasExited -or $Editor.StartTime.ToFileTimeUtc() -ne $created) { throw 'editor_generation_changed' }
             Start-Sleep -Milliseconds 25
             $left=[DtdCpuWindow]::FindMotionPicker($Window,$id)
             if ($left -ne [IntPtr]::Zero -and $left -ne $pick) { throw 'owned_picker_replaced_or_warning' }
             if ($left -eq [IntPtr]::Zero -and ![DtdTinyVmdUi]::NoOwnedModal($Window,$id)) { throw 'unexpected_import_modal' }
             $ready=($left -eq [IntPtr]::Zero -and [DtdTinyVmdUi]::EditorForeground($Window))
          } until ($ready -or $wait.ElapsedMilliseconds -gt 7000)
          if (!$ready) { throw 'owned_picker_dispatch_timeout' }
          Read-ActionRow $tag $q0 $before $target $true $false
       }
       function Do-History([int]$tag,[int]$cmd,[int]$prev,[bool]$undoAfter,[bool]$redoAfter) {
          Verify-OwnedState
          $before=Read-ActualFrame
          if ($before -ne $prev) { throw 'unexpected_history_start_frame' }
          $q0=[Diagnostics.Stopwatch]::GetTimestamp()
          [DtdTinyVmdUi]::History($Window,$id,$tid,$cmd)
          Read-ActionRow $tag $q0 $before 37 $undoAfter $redoAfter
       }
       function RootX([int]$frame,[double]$want) {
          Assert-Seek $frame
          $actual=0.0
          if (![DtdTinyVmdUi]::TryRootX($Window,[ref]$actual) -or [math]::Abs($actual-$want) -gt .0051) {
              throw 'tiny_ui_root_pose_does_not_match'
          }
          return @{frame=$frame;root_x_ui=$actual}
       }

       [DtdTinyVmdUi]::SelectOwnedGrid($Window,$id,$tid)
       Verify-OwnedState
       if ((Read-ActualFrame) -ne 0) { throw 'fresh_editor_not_at_zero' }
       Assert-HistoryFlags $false $false
       $ui=@()
       $poses=@()
       Assert-Seek 37
       $ui+=@(Do-Import 1 37)
       if ($VerifyUiRoot) {
          $poses+=RootX 43 (1.0/12.0) # first interpolation before duplicate
          $poses+=RootX 45 (-.75)
       } else { Assert-Seek 45 }
       $ui+=@(Do-History 2 400 45 $false $true)
       $ui+=@(Do-History 3 401 37 $true $false) # immediate: do not seek/change pose between Undo and Redo
       if ($VerifyUiRoot) { $poses+=RootX 45 (-.75) }
       Assert-Seek 100
       $ui+=@(Do-Import 4 100)
       if ($VerifyUiRoot) { $poses+=RootX 108 (-.75) }
       if ((LockedHash) -cne $tagged) { throw 'tiny_fixture_changed_after_import' }
       return @{pid=$id;tid=$tid;process_created_100ns=$created;qpc_frequency=$hz;ui=$ui;
                ui_pose_samples=$poses;timing_claim=$false}
    } finally { $file.Dispose() }
 } catch {
    $m=$_.Exception.Message
    if ($m -cmatch '^[a-z][a-z0-9_]{1,80}$') { throw "Tiny VMD UI rejected: $m" }
    throw 'Tiny VMD UI rejected: native_or_filesystem_failure'
 }
}
