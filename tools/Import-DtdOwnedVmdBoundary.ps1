# Dot-source after stage helper extracts existing DtdCpuWindow with no other side effects.
function Import-DtdOwnedVmdOnly {
 [CmdletBinding()]
 param([Parameter(Mandatory)][Diagnostics.Process]$Editor,
       [Parameter(Mandatory)][IntPtr]$Window,
       [Parameter(Mandatory)][string]$Motion,
       [switch]$VerifyUiRoot,
       [ValidateRange(10,90)][int]$ImportTimeoutSeconds=45)
 if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or !$env:RUNNER_TEMP) {
    throw 'Owned VMD adapter requires disposable hosted Windows.'
 }
 $ErrorActionPreference='Stop'
 try {
    if (!('DtdCpuWindow' -as [type])) {
        $null=Add-Type -Path (Join-Path $PSScriptRoot 'DtdCpuWindow.owned-vmd.cs')
    }
    if (!('DtdOwnedVmdReadout' -as [type])) {
        $null=Add-Type -Path (Join-Path $PSScriptRoot 'DtdOwnedVmdReadout.cs')
    }
    $file=Get-Item -LiteralPath $Motion -Force
    $directory=[IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd([IO.Path]::DirectorySeparatorChar)
    $prefix=$directory+[IO.Path]::DirectorySeparatorChar
    if ($file -isnot [IO.FileInfo] -or $file.LinkType -or
        ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0 -or
        !$file.FullName.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) {
       throw 'vmd_not_owned_regular_file'
    }
    # Qualify every parent inside owned local scope, not real user / UNC storage.
    $p=$file.Directory
    while ($p -and !$p.FullName.Equals($directory,[StringComparison]::OrdinalIgnoreCase)) {
       if (($p.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0 -or $p.LinkType) { throw 'vmd_reparse_ancestor' }
       $p=$p.Parent
    }
    if (!$p) { throw 'vmd_owned_root_mismatch' }
    $name=$file.Name
    switch -CaseSensitive ($name) {
     'vmd-ascending-12000.vmd' {
        $length=1332074
        $sha='5996fcc9a75b978863f69a1f8dc8d3e115ed9e35e7470e59a0d6e3f7b3962f5c'
        $frames=@(1,289,6001,12000,300,1)
        $values=@(foreach($n in $frames){(($n%289)-144)/128.0})
        $kinds=@('key','key','key','key','key_rewind','key_return')
     }
     'vmd-fallback-tiny.vmd' {
        $length=629
        $sha='f50da2bd8b269775132dcfc33835d91a9044c3af7b2cca79964f67433b9ddbb4'
        $frames=@(2,5,6,8,9,11,5)
        $values=@(.125,.5,(.5+(-.75-.5)/3),-.75,(-.75+(.875+.75)/3),.875,.5)
        $kinds=@('key','key','interpolated_nonkey','duplicate_last_wins','interpolated_nonkey','key','key_rewind')
     }
     'vmd-packed-boundary.vmd' {
        if ($env:DTD_VMD_PACKED_BOUNDARY_TAPE -cne '1') { throw 'boundary_vmd_outside_owned_scope' }
        $length=1332074
        $sha='b9cc7fb6d163e00b216d08843c60a7f83af5c092aa990e09bd467341c91e63cd'
        $frames=@(1,4,6,12000,4)
        $values=@(foreach($n in $frames){(($n-1)/4096.0)})
        $kinds=@('key','key','key','key','key_rewind')
     }
     default {throw 'unknown_owned_vmd_fixture'}
    }
    $lock=[IO.File]::Open($file.FullName,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    try {
       # This temporary runner-generated file cannot be replaced or rewritten while read-locked.
       $h=[Security.Cryptography.SHA256]::Create()
       try { $digest=[Convert]::ToHexString($h.ComputeHash($lock)).ToLowerInvariant() }
       finally { $h.Dispose() }
       if ($lock.Length -ne $length -or $digest -cne $sha) { throw 'vmd_exact_bytes_mismatch' }
       $id=[uint32]$Editor.Id;$birth=$Editor.StartTime.ToFileTimeUtc()
       $tid=[DtdCpuWindow]::EditorThread($Window,$id)
       [DtdOwnedVmdReadout]::SelectOwnedGrid($Window,$id,$tid)
       if ([DtdCpuWindow]::PlayState($Window) -or [DtdCpuWindow]::MenuChecked($Window,299,0)) {
          throw 'expected_normal_stopped_editor'
       }
       [DtdOwnedVmdReadout]::Seek($Window,$id,$tid,0)
       if ([DtdOwnedVmdReadout]::CurrentFrame($Window) -ne 0) { throw 'import_offset_not_zero' }
       [DtdCpuWindow]::OpenMotionPicker($Window)
       $wait=[Diagnostics.Stopwatch]::StartNew()
       do {
          if ($Editor.HasExited -or $Editor.StartTime.ToFileTimeUtc() -ne $birth) { throw 'editor_generation_changed' }
          Start-Sleep -Milliseconds 25
          $picker=[DtdCpuWindow]::FindMotionPicker($Window,$id)
       } until ($picker -ne [IntPtr]::Zero -or $wait.ElapsedMilliseconds -gt 5000)
       if (![DtdOwnedVmdReadout]::PickerForeground($picker,$Window,$id)) { throw 'owned_motion_picker_not_foreground' }
       $start=[Diagnostics.Stopwatch]::GetTimestamp()
       [DtdCpuWindow]::SubmitMotionPicker($Window,$id,$picker,$file.FullName)
       $wait.Restart()
       do {
          if ($Editor.HasExited -or $Editor.StartTime.ToFileTimeUtc() -ne $birth) { throw 'editor_generation_changed' }
          Start-Sleep -Milliseconds 25
          $pending=[DtdCpuWindow]::FindMotionPicker($Window,$id)
          if ($pending -ne [IntPtr]::Zero -and $pending -ne $picker) { throw 'owned_motion_picker_replaced_or_warning' }
          if ($pending -eq [IntPtr]::Zero -and [DtdOwnedVmdReadout]::KnownPickerClosing($Window,$picker,$id,$tid)) {
             $pending=$picker
          } elseif ($pending -eq [IntPtr]::Zero -and [DtdOwnedVmdReadout]::IsOtherOwnedModal($Window,$id)) {
             throw 'motion_import_distinct_dialog_rejected'
          }
       } until ($pending -eq [IntPtr]::Zero -or $wait.Elapsed.TotalSeconds -ge $ImportTimeoutSeconds)
       if ($pending -ne [IntPtr]::Zero) { throw 'owned_motion_picker_timeout' }
       # A successful bounded synchronous state query drains past the file picker dispatch.
       # It signals completion of the UI action, not necessarily acceptance of all keys.
       [DtdOwnedVmdReadout]::VerifySelectedGrid($Window,$id,$tid)
       if ([DtdOwnedVmdReadout]::CurrentFrame($Window) -ne 0 -or [DtdCpuWindow]::PlayState($Window)) {
          throw 'motion_import_phase_changed'
       }
       $end=[Diagnostics.Stopwatch]::GetTimestamp()
    } finally { $lock.Dispose() }

    $checks=@()
    for ($i=0;$i -lt $frames.Count;$i++) {
       if ($Editor.HasExited -or $Editor.StartTime.ToFileTimeUtc() -ne $birth -or [DtdCpuWindow]::PlayState($Window)) {
          throw 'seek_phase_or_generation_changed'
       }
       $q0=[Diagnostics.Stopwatch]::GetTimestamp()
       [DtdOwnedVmdReadout]::Seek($Window,$id,$tid,[int]$frames[$i])
       $pose=$null
       if ($VerifyUiRoot) {
           $x=0.0
           if (![DtdOwnedVmdReadout]::TryRootX($Window,[ref]$x)) { throw 'owned_root_readout_missing' }
           # UI is the product fixed-two-decimal rendering of raw Root X.
           if ([math]::Abs($x-[double]$values[$i]) -gt .0051) { throw 'root_readout_does_not_match_fixture' }
           $pose=$x
       }
       $current=[DtdOwnedVmdReadout]::CurrentFrame($Window)
       $q1=[Diagnostics.Stopwatch]::GetTimestamp()
       if ($current -ne $frames[$i]) { throw 'live_frame_readout_changed' }
       $checks+=@{frame=$current;tag=$kinds[$i];window_qpc=@($q0,$q1);root_x_ui=$pose;expected_root_x=$values[$i]}
    }
    $status=if($VerifyUiRoot){'owned_ui_pose_and_seek_verified'}else{'picker_complete_and_seek_echo_only'}
    return @{status=$status;
       fixture=$name;pid=$id;process_created_100ns=$birth;ui_tid=$tid;qpc_hz=[Diagnostics.Stopwatch]::Frequency;
       import_command_qpc=@($start,$end);observed_frame_zero_before_import=$true;seek_rows=$checks;
       timing_claim=$false;undo_or_structural_equivalence_claim=$false}
 } catch {
    $m=$_.Exception.Message
    # Never forward a path-containing PowerShell diagnostic from Get-Item/Open or UI.
    if ($m -cmatch '^[a-z][a-z0-9_]{1,80}$') { throw "Owned VMD adapter rejected: $m" }
    throw 'Owned VMD adapter rejected: native_or_filesystem_failure'
 }
}
