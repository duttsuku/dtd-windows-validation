function Measure-PublicDtdCpu {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][Diagnostics.Process]$Editor,
        [Parameter(Mandatory)][uint32]$EditorThread,
        [Parameter(Mandatory)][scriptblock]$ReadState,
        [Parameter(Mandatory)][ValidateSet('ray-off-play-a','ray-off-stopped','ray-off-play-b')][string]$Label,
        [ValidateRange(8,20)][int]$Seconds = 12,
        [switch]$DrawGateObservation
    )
    if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') {
        throw 'CPU capture requires a disposable GitHub-hosted Windows runner.'
    }
    $Editor.Refresh()
    if ($Editor.HasExited -or $Editor.ProcessName -cne 'MikuDanceStudio') { throw 'Expected the live DTD test process.' }
    $created = $Editor.StartTime.ToFileTimeUtc()
    $expectedPlaying = $Label -ne 'ray-off-stopped'
    function Assert-State {
        $state = & $ReadState
        if ($state.Playing -isnot [bool] -or $state.Playing -ne $expectedPlaying -or
            $state.NormalMode -ne $true -or $state.MmeEnabled -ne $false -or
            [string]::IsNullOrWhiteSpace($state.Layout)) {
            throw 'Cannot verify expected playback state, layout and default graphics mode.'
        }
        if (!$DrawGateObservation -and ($state.CursorProxy -isnot [double] -or ![double]::IsFinite($state.CursorProxy) -or $state.CursorProxy -lt 0)) {
            throw 'Cannot verify the motion pixel proxy.'
        }
        return $state
    }
    function Read-Threads {
        $Editor.Refresh()
        $rows = @{}
        foreach ($thread in $Editor.Threads) {
            try {
                $birth = $thread.StartTime.ToFileTimeUtc()
                $user = $thread.UserProcessorTime.TotalSeconds
                $kernel = $thread.PrivilegedProcessorTime.TotalSeconds
                if ($thread.StartTime.ToFileTimeUtc() -ne $birth -or $birth -lt $created) { continue }
                $rows["$($thread.Id):$birth"] = @{ Tid=$thread.Id; Created100ns=$birth; User=$user; Kernel=$kernel }
            } catch [System.ComponentModel.Win32Exception] {
                # Terminated or inaccessible during snapshot. The coverage check counts its absence.
            } catch [System.InvalidOperationException] {
                # No live handle. Reject if coverage or the window thread disappears.
            }
        }
        return $rows
    }
    $viewBefore = Assert-State
    $direct = $env:DTD_DIRECT_THREAD_PROBE -ceq '1'
    $nativeBefore=$null
    $nativeAfter=$null
    if ($direct) {
        if (!('DtdDirectThreadCpu' -as [type])) { Add-Type -Path (Join-Path $PSScriptRoot 'DtdDirectThreadCpu.cs') }
        try { $nativeBefore=[DtdDirectThreadCpu]::Take($Editor,[int]$EditorThread,$true,$true) }
        catch { Write-Host 'Direct thread snapshot before unavailable; legacy window continues.' }
    }
    $outerBegin = [Diagnostics.Stopwatch]::GetTimestamp()
    $Editor.Refresh()
    $cpu0 = $Editor.TotalProcessorTime.TotalSeconds
    $beginRows = Read-Threads
    $innerBegin = [Diagnostics.Stopwatch]::GetTimestamp()
    Start-Sleep -Seconds $Seconds
    $innerEnd = [Diagnostics.Stopwatch]::GetTimestamp()
    $endRows = Read-Threads
    $Editor.Refresh()
    $cpu1 = $Editor.TotalProcessorTime.TotalSeconds
    $outerEnd = [Diagnostics.Stopwatch]::GetTimestamp()
    if ($direct -and $nativeBefore) {
        try { $nativeAfter=[DtdDirectThreadCpu]::Take($Editor,[int]$EditorThread,$false,$true) }
        catch { Write-Host 'Direct thread snapshot after unavailable; legacy window continues.' }
    }
    if ($Editor.HasExited -or $Editor.StartTime.ToFileTimeUtc() -ne $created) { throw 'Editor lifetime changed.' }
    $viewAfter = Assert-State
    $motion=$null
    if (!$DrawGateObservation) {
        $motion = [math]::Abs($viewAfter.CursorProxy - $viewBefore.CursorProxy)
        if (($expectedPlaying -and $motion -lt 3.0) -or (!$expectedPlaying -and $motion -gt 1.0)) {
            throw 'Model movement does not confirm expected playback; reject the sample.'
        }
    }
    if ($viewAfter.Layout -cne $viewBefore.Layout) { throw 'Editor layout changed during phase.' }
    $records = @(
        foreach ($key in $beginRows.Keys) {
            if (!$endRows.ContainsKey($key)) { continue }
            $a=$beginRows[$key]; $b=$endRows[$key]
            $u=$b.User-$a.User; $k=$b.Kernel-$a.Kernel
            if ($u -ge 0 -and $k -ge 0) {
                @{ Tid=$a.Tid; Created100ns=$a.Created100ns; User=$u; Kernel=$k; Total=($u+$k) }
            }
        }
    )
    if (@($records | Where-Object { $_.Tid -eq $EditorThread }).Count -ne 1 -or $cpu1 -le $cpu0) {
        throw 'Missing window-thread generation or process CPU counters.'
    }
    [ordered]@{
        format=1; label=$Label; pid=$Editor.Id; process_created_100ns=$created; window_tid=$EditorThread
        outer_begin=$outerBegin; inner_begin=$innerBegin; inner_end=$innerEnd; outer_end=$outerEnd
        frequency=[Diagnostics.Stopwatch]::Frequency; process_cpu=($cpu1-$cpu0); threads=$records
        observed_model_movement_px=$motion
        draw_gate_observation=[bool]$DrawGateObservation
        native_thread_start=$nativeBefore; native_thread_end=$nativeAfter
    }
}
