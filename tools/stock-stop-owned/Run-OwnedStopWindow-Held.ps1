#requires -Version 7.2
# Held, dot-source in the owning hosted PowerShell process. Runs no UI work on import.
function Assert-DtdStopHost {
    if (!$IsWindows -or ![Environment]::Is64BitProcess -or
        $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_OS -cne 'Windows' -or
        $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or
        $env:GITHUB_REPOSITORY -cne 'duttsuku/dtd-windows-validation' -or
        !$env:RUNNER_TEMP -or ![Diagnostics.Stopwatch]::IsHighResolution) { throw 'stop_host' }
    $d=Get-Item -LiteralPath $env:RUNNER_TEMP -Force
    if ($d -isnot [IO.DirectoryInfo] -or ($d.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'stop_temp' }
    return $d.FullName
}
function New-DtdStopProbeSettings {
    $base=Assert-DtdStopHost
    $nonce=[Guid]::NewGuid().ToString('N')
    $dir=[IO.Directory]::CreateDirectory((Join-Path $base ('owned-stop-'+$nonce))).FullName
    $log=Join-Path $dir 'native.bin'
    if ([IO.File]::Exists($log)) { throw 'stop_bootstrap' }
    [pscustomobject]@{Root=$dir;Log=$log;Nonce=$nonce;Environment=@{
        DTD_VB_PAUSE_NATIVE_LOG=$log;DTD_VB_PAUSE_NATIVE_NONCE=$nonce
    }}
}
function Import-DtdStopPublicUi {
    param([Parameter(Mandatory)][string]$PublicWindow,[Parameter(Mandatory)][string]$OwnedUi)
    $null=Assert-DtdStopHost
    if(('DtdPublicWindow' -as [type]) -or ('DtdOwnedPaceUi' -as [type])){throw 'stop_preloaded_types'}
    $pins=@('14a4110c22d6f26415da3fa7021dc1d88d8c1d7b4cda64a2ab11a3b5f8bbf39a',
            '344dae162de5bc01c5d7e6545fd3630e00ff53ad2bef64469835c9f8b4cd0803')
    $files=@($PublicWindow,$OwnedUi)
    for($i=0;$i -lt 2;$i++){
        $f=Get-Item -LiteralPath $files[$i] -Force
        if($f -isnot [IO.FileInfo] -or ($f.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
           (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash.ToLowerInvariant() -cne $pins[$i]){throw 'stop_ui_pin'}
        Add-Type -Path $f.FullName
    }
    $script:DtdStopPinnedUiImported=$true
}
function Invoke-DtdOwnedStopWindow {
    [CmdletBinding()]
    param([Parameter(Mandatory)][Diagnostics.Process]$Actor,
          [Parameter(Mandatory)][IntPtr]$Editor,
          [Parameter(Mandatory)][string]$Exe,
          [Parameter(Mandatory)][string]$PeSha,
          [Parameter(Mandatory)][string]$Grid,
          [Parameter(Mandatory)]$Scope,
          [Parameter(Mandatory)][string]$Bridge,
          [Parameter(Mandatory)][string]$BridgeSha,
          [Parameter(Mandatory)][string]$Decoder,
          [Parameter(Mandatory)][string]$DecoderSha,
          [Parameter(Mandatory)][string]$QuietProof,
          [Parameter(Mandatory)][string]$QuietProofSha,
          [Parameter(Mandatory)][string]$AllowedMenuLabel,
          [switch]$EnableDiagnosticMenu299,
          [switch]$VerifiedStockSetupFromOwnedCaller)
    $ErrorActionPreference='Stop'
    $phase='preflight'
    try {
        $base=Assert-DtdStopHost
        if(!$VerifiedStockSetupFromOwnedCaller -or !$script:DtdStopPinnedUiImported -or
           $Scope.Nonce -cnotmatch '^[a-f0-9]{32}$' -or $Scope.Nonce -ceq ('0'*32) -or
           $Scope.Root -cne (Join-Path $base ('owned-stop-'+$Scope.Nonce)) -or
           $Scope.Log -cne (Join-Path $Scope.Root 'native.bin') -or
           $AllowedMenuLabel -cnotin @('Low power mode','省電力を切り替え') -or
           !('DtdPublicWindow' -as [type]) -or !('DtdOwnedPaceUi' -as [type])){throw 'stop_preflight'}
        function Exact-File([string]$path,[string]$hash) {
            $p=Get-Item -LiteralPath $path -Force
            if($hash -cnotmatch '^[a-f0-9]{64}$' -or $p -isnot [IO.FileInfo] -or
               ($p.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
               (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() -cne $hash){throw 'stop_hash'}
        }
        foreach($p in @($Exe,$Grid)){
            $p=[IO.Path]::GetFullPath($p)
            if(!$p.StartsWith($Scope.Root.TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'stop_scope'}
            for($d=(Get-Item -LiteralPath $p -Force).Directory;$null -ne $d;$d=$d.Parent){
                if($d.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'stop_reparse'}
                if($d.FullName.Equals($Scope.Root,[StringComparison]::OrdinalIgnoreCase)){break}
            }
            if($null -eq $d){throw 'stop_scope'}
        }
        $gridSha='b09b4e61ec3ba5f887a31b59170f664d5b1aad8e1b76419d8a4baea044c80abd'
        if((Get-Item -LiteralPath $Grid).Length -ne 1590151){throw 'stop_fixture'}
        Exact-File $Grid $gridSha
        Exact-File $Exe $PeSha
        Exact-File $Bridge $BridgeSha
        Exact-File $Decoder $DecoderSha
        Exact-File $QuietProof $QuietProofSha
        if(!('DtdStopFence' -as [type])){
            Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;
public static class DtdStopFence {
  [DllImport("kernel32", SetLastError=true)] static extern SafeWaitHandle OpenThread(uint a, bool i, uint tid);
  [DllImport("kernel32")] static extern uint GetThreadId(SafeWaitHandle h);
  [DllImport("kernel32")] static extern uint GetProcessIdOfThread(SafeWaitHandle h);
  [DllImport("kernel32")] static extern bool GetThreadTimes(SafeWaitHandle h,out long c,out long x,out long k,out long u);
  [DllImport("user32")] static extern IntPtr GetMenu(IntPtr h);
  [DllImport("user32")] static extern int GetMenuItemCount(IntPtr h);
  [DllImport("user32")] static extern IntPtr GetSubMenu(IntPtr h,int p);
  [DllImport("user32")] static extern uint GetMenuItemID(IntPtr h,int p);
  [DllImport("user32")] static extern uint GetMenuState(IntPtr h,uint p,uint flags);
  [DllImport("user32", CharSet=CharSet.Unicode)] static extern int GetMenuString(IntPtr h,uint p,StringBuilder s,int n,uint flags);
  [DllImport("user32")] static extern IntPtr GetDlgItem(IntPtr h,int id);
  [DllImport("user32")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);
  [DllImport("user32")] static extern IntPtr SendMessageTimeout(IntPtr h,uint m,IntPtr a,IntPtr b,uint f,uint ms,out IntPtr result);
  [DllImport("user32")] static extern bool PostMessage(IntPtr h,uint m,IntPtr a,IntPtr b);
  public static SafeWaitHandle Hold(uint tid) { return OpenThread(0x800,false,tid); }
  public static long Birth(SafeWaitHandle h,uint pid,uint tid) {
    long c,x,k,u;
    return !h.IsInvalid && GetThreadId(h)==tid && GetProcessIdOfThread(h)==pid && GetThreadTimes(h,out c,out x,out k,out u) ? c : 0;
  }
  static void Scan(IntPtr m,string label,int depth,ref int n,ref int state,int[] left) {
    if(m==IntPtr.Zero || depth>8 || left[0]--<=0) {state=-1;n+=2;return;}
    int count=GetMenuItemCount(m);
    if(count<0 || count>256) {state=-1;n+=2;return;}
    for(int j=0;j<count;j++) {
      var sub=GetSubMenu(m,j);
      if(sub!=IntPtr.Zero) {Scan(sub,label,depth+1,ref n,ref state,left);continue;}
      if(GetMenuItemID(m,j)!=299) continue;
      n++;
      var t=new StringBuilder(128);
      uint f=GetMenuState(m,(uint)j,0x400);
      state=GetMenuString(m,(uint)j,t,128,0x400)>0 && t.ToString()==label && f!=UInt32.MaxValue && (f&3)==0 ? ((f&8)!=0?1:0) : -1;
    }
  }
  public static int Mode(IntPtr h,uint pid,uint tid,string label) {
    int n=0,state=-1;
    Scan(GetMenu(h),label,0,ref n,ref state,new int[]{128});
    var c=GetDlgItem(h,552);uint p;
    IntPtr v;
    if(n!=1 || state<0 || c==IntPtr.Zero || GetWindowThreadProcessId(c,out p)!=tid || p!=pid ||
       SendMessageTimeout(c,0xF0,IntPtr.Zero,IntPtr.Zero,2,250,out v)==IntPtr.Zero || v.ToInt64()!=state) return -1;
    return state;
  }
  public static bool PostMode(IntPtr h) { return PostMessage(h,0x0111,new IntPtr(299),IntPtr.Zero); }
}
'@
        }
        $phase='identity'
        $ownerPid=[uint32]$Actor.Id
        $tid=[DtdOwnedPaceUi]::UniqueEditorThread($Editor,$ownerPid)
        $born=$Actor.StartTime.ToFileTimeUtc()
        $held=[DtdStopFence]::Hold($tid)
        try {
            $uiBorn=[DtdStopFence]::Birth($held,$ownerPid,$tid)
            if($uiBorn -le 0){throw 'stop_identity'}
            function Check-Actor {
                $Actor.Refresh()
                if($Actor.HasExited -or [DtdPublicWindow]::FindEditor($ownerPid) -ne $Editor -or
                   ![DtdOwnedPaceUi]::ExactProcessImage($Actor.SafeHandle,$ownerPid,$born,$Exe) -or
                   ![DtdOwnedPaceUi]::Foreground($Editor,$ownerPid,$tid) -or
                   [DtdOwnedPaceUi]::OwnedDialogs($Editor,$ownerPid,$tid) -ne 0 -or
                   [DtdStopFence]::Birth($held,$ownerPid,$tid) -ne $uiBorn){throw 'stop_identity'}
            }
            Check-Actor
            $phase='menu'
            $mode=[DtdStopFence]::Mode($Editor,$ownerPid,$tid,$AllowedMenuLabel)
            if($mode -lt 0){throw 'stop_menu'}
            if($mode -eq 0){
                if(!$EnableDiagnosticMenu299 -or ![DtdStopFence]::PostMode($Editor)){throw 'stop_menu'}
                $until=[Diagnostics.Stopwatch]::GetTimestamp()+[Diagnostics.Stopwatch]::Frequency
                while([Diagnostics.Stopwatch]::GetTimestamp() -lt $until){
                    Check-Actor
                    if([DtdStopFence]::Mode($Editor,$ownerPid,$tid,$AllowedMenuLabel) -eq 1){break}
                    Start-Sleep -Milliseconds 35
                }
            }
            if([DtdStopFence]::Mode($Editor,$ownerPid,$tid,$AllowedMenuLabel) -ne 1){throw 'stop_menu'}
            $modeOrigin=if($mode -eq 0){'explicit_diagnostic_menu299_toggle'}else{'observed_menu299_already_checked'}
            $phase='quiet'
            $freq=[Diagnostics.Stopwatch]::Frequency
            $begin=[Diagnostics.Stopwatch]::GetTimestamp()+2*$freq
            $end=$begin+12*$freq
            $trailing=$end+2*$freq
            # No app queries, input, capture, filesystem or process polls occur here.
            while([Diagnostics.Stopwatch]::GetTimestamp() -lt $trailing){Start-Sleep -Milliseconds 100}
            $phase='close'
            Check-Actor
            if([DtdStopFence]::Mode($Editor,$ownerPid,$tid,$AllowedMenuLabel) -ne 1 -or
               ![DtdPublicWindow]::PostPoseClose($Editor,$ownerPid) -or
               !$Actor.WaitForExit(12000) -or $Actor.ExitCode -ne 0){throw 'stop_close'}
            $phase='receipt'
            Exact-File $Grid $gridSha
            Exact-File $Exe $PeSha
            $t=Get-Item -LiteralPath $Scope.Log -Force
            if($t -isnot [IO.FileInfo] -or ($t.Attributes -band [IO.FileAttributes]::ReparsePoint) -or $t.Length -gt 53120100){throw 'stop_tape'}
            $out=@(& python -I -B $Bridge $Decoder $QuietProof $Scope.Log $Scope.Nonce $ownerPid $tid $born $uiBorn $freq $begin $end $modeOrigin 2>$null)
            if($LASTEXITCODE -ne 0 -or $out.Count -ne 1){throw 'stop_receipt'}
            return ($out[0] | ConvertFrom-Json -ErrorAction Stop)
        } finally {if($null -ne $held){$held.Dispose()}}
    } catch {
        # Fixed category only, never the PowerShell ErrorRecord or an arbitrary child stream.
        return [ordered]@{status='owned_stop_not_qualified';phase=$phase;cpu=$null;actual_display_fps=$null}
    }
}
