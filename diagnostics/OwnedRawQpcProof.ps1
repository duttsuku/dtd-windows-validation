# Private owner marker witnesses never go to console.
function New-DtdPrivateRawQpcAnchor([string]$Helper) {
    try {
        $r=Invoke-TraceNativeBounded -Exe $Helper -Arguments @('anchor') -TimeoutMs 3000
        if ($r.Code -ne 0) { return $null }
        $a=$r.Out | ConvertFrom-Json -ErrorAction Stop
        if ($a.status -cne 'private_raw_qpc_anchor' -or $a.frequency -ne [Diagnostics.Stopwatch]::Frequency) { return $null }
        return $a
    } catch { return $null }
}
function Get-DtdOwnedRawQpcProof {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Helper,[Parameter(Mandatory)][hashtable]$Trace,
          [Parameter(Mandatory)]$Stopped,[Parameter(Mandatory)][object[]]$Windows,
          $Pre,$Post,[switch]$BothSdkLossVerified)
    if (!$BothSdkLossVerified -or !$Pre -or !$Post -or $Windows.Count -ne 3 -or
        $Trace.Active -or $Pre.before -lt $Stopped.trace_begin_qpc -or $Post.after -gt $Stopped.trace_stop_qpc -or
        $Stopped.merge.session_token -cne $Trace.Token -or $Stopped.merge.output_absent_before -ne $true) {
        return @{status='raw_qpc_anchor_unverified';reason='invalid_outer_witness'}
    }
    try {
        $before=Get-TraceOwnedFileSnapshot -Trace $Trace -Role merged
        Assert-TraceSnapshotMatch -Observed $before.file -Pinned $Stopped.merged.file
        $argsv=@('verify',$Trace.Leaf,[string]$Windows[0].frequency,[string]$Windows[0].inner_begin,[string]$Windows[-1].inner_end)
        $argsv+=@(foreach ($a in $Pre,$Post) {
            foreach ($k in 'pid','tid','before','work_begin','work_end','after') { [string]$a.$k }
        })
        $r=Invoke-TraceNativeBounded -Exe $Helper -Arguments $argsv -TimeoutMs 50000
        $after=Get-TraceOwnedFileSnapshot -Trace $Trace -Role merged
        Assert-TraceSnapshotMatch -Observed $after.file -Pinned $Stopped.merged.file
        $v=$r.Out | ConvertFrom-Json -ErrorAction Stop
        if ($r.Code -eq 0 -and $v.status -ceq 'raw_qpc_anchors_verified' -and
            $v.inside_pre -ge 2 -and $v.inside_post -ge 2) {
            return @{status='raw_qpc_anchors_verified';inside_pre=[int]$v.inside_pre;inside_post=[int]$v.inside_post}
        }
        $reasons=@('arguments','anchor_brackets','owned_path','open_trace','header_clock_or_loss',
                   'consume_or_lifetime','event_layout','anchor_events_missing')
        if ($r.Code -eq 2 -and $v.status -ceq 'raw_qpc_anchor_unverified' -and $v.reason -cin $reasons) {
            return @{status='raw_qpc_anchor_unverified';reason=$v.reason;profile_rows=[int]$v.profile_rows
                     layout_rejects=[int]$v.layout_rejects;inside_pre=[int]$v.inside_pre;inside_post=[int]$v.inside_post
                     lifetime_pre=[int]$v.lifetime_pre;lifetime_post=[int]$v.lifetime_post}
        }
    } catch {}
    return @{status='raw_qpc_anchor_unverified';reason='proof_transport'}
}
