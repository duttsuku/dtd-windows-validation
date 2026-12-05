#requires -Version 7.2
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$WindowSeam,
    [Parameter(Mandatory)][string]$WindowSeamSha,
    [Parameter(Mandatory)][string]$RuntimeRoot,
    [Parameter(Mandatory)][string]$RuntimeManifest,
    [Parameter(Mandatory)][string]$RuntimeManifestSha,
    [Parameter(Mandatory)][string]$ExpectedPeSha,
    [Parameter(Mandatory)][string]$GridFixture,
    [Parameter(Mandatory)][string]$PublicUi,
    [Parameter(Mandatory)][string]$OwnedUi,
    [Parameter(Mandatory)][string]$Bridge,
    [Parameter(Mandatory)][string]$BridgeSha,
    [Parameter(Mandatory)][string]$Decoder,
    [Parameter(Mandatory)][string]$DecoderSha,
    [Parameter(Mandatory)][string]$QuietProof,
    [Parameter(Mandatory)][string]$QuietProofSha,
    [ValidateSet('Low power mode','省電力を切り替え')][string]$AllowedMenuLabel='Low power mode',
    [switch]$EnableDiagnosticMenu299
)
$ErrorActionPreference='Stop'
$phase='host';$actor=$null;$root=$null
function Need([bool]$ok){if(!$ok){throw 'stop_rejected'}}
function CheckFile([string]$path,[string]$sha) {
    $p=Get-Item -LiteralPath $path -Force
    Need ($p -is [IO.FileInfo] -and !($p.Attributes -band [IO.FileAttributes]::ReparsePoint) -and
          $sha -cmatch '^[a-f0-9]{64}$' -and (Get-FileHash -LiteralPath $p.FullName -Algorithm SHA256).Hash.ToLowerInvariant() -ceq $sha)
}
try{
    Need ($IsWindows -and [Environment]::Is64BitProcess -and $env:GITHUB_ACTIONS -ceq 'true' -and
          $env:RUNNER_OS -ceq 'Windows' -and $env:RUNNER_ENVIRONMENT -ceq 'github-hosted' -and
          $env:GITHUB_REPOSITORY -ceq 'duttsuku/dtd-windows-validation' -and $env:GITHUB_REF_NAME -ceq 'diagnostics/night-owned-stop-quiet-20261206')
    CheckFile $WindowSeam $WindowSeamSha
    . $WindowSeam
    Import-DtdStopPublicUi $PublicUi $OwnedUi
    $phase='fresh_runtime'
    $scope=New-DtdStopProbeSettings;$root=$scope.Root
    $bin=Join-Path $root 'bin'
    $null=[IO.Directory]::CreateDirectory($bin)
    $source=(Get-Item -LiteralPath $RuntimeRoot).FullName.TrimEnd('\')
    $temp=(Assert-DtdStopHost).TrimEnd('\')
    Need ($source.StartsWith($temp+'\',[StringComparison]::OrdinalIgnoreCase))
    CheckFile $RuntimeManifest $RuntimeManifestSha
    $manifest=Get-Content -LiteralPath $RuntimeManifest -Raw | ConvertFrom-Json -AsHashtable
    Need ($manifest.schema -ceq 'DTD-owned-runtime/1' -and $manifest.files.Count -ge 1 -and $manifest.files.Count -le 100)
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach($entry in $manifest.files){
        $rel=$entry.path
        Need ($rel -cmatch '^[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)*$' -and $seen.Add($rel))
        foreach($part in $rel.Split('/')){Need ($part -notin @('.','..') -and !$part.EndsWith('.'))}
        Need ([IO.Path]::GetExtension($rel) -cin @('.exe','.dll','.fx','.fxh','.xml','.txt'))
        $f=(Get-Item -LiteralPath (Join-Path $source $rel) -Force)
        for($d=$f.Directory;$null -ne $d;$d=$d.Parent){
            Need (!($d.Attributes -band [IO.FileAttributes]::ReparsePoint))
            if($d.FullName -ieq $temp){break}
        }
        Need ($null -ne $d)
        CheckFile $f.FullName $entry.sha256
        $out=Join-Path $bin $rel
        $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($out))
        [IO.File]::Copy($f.FullName,$out,$false)
        CheckFile $out $entry.sha256
    }
    $exe=Join-Path $bin 'MikuDanceStudio.exe'
    CheckFile $exe $ExpectedPeSha
    $grid=Join-Path $root 'grid-24576.pmx'
    $gridSha='b09b4e61ec3ba5f887a31b59170f664d5b1aad8e1b76419d8a4baea044c80abd'
    CheckFile $GridFixture $gridSha
    [IO.File]::Copy($GridFixture,$grid,$false)
    CheckFile $grid $gridSha
    Need ((Get-Item -LiteralPath $grid).Length -eq 1590151)
    Add-Type -AssemblyName System.Drawing
    Add-Type -AssemblyName System.Windows.Forms
    $phase='owned_editor'
    $si=[Diagnostics.ProcessStartInfo]::new($exe)
    $si.WorkingDirectory=$bin;$si.UseShellExecute=$false
    $si.RedirectStandardOutput=$true;$si.RedirectStandardError=$true
    foreach($k in @($si.Environment.Keys)){if($k -match '^(DTD_|MIKUDANCESTUDIO_|MME_|MMEFFECT_)'){$null=$si.Environment.Remove($k)}}
    foreach($k in $scope.Environment.Keys){$si.Environment[$k]=$scope.Environment[$k]}
    $actor=[Diagnostics.Process]::Start($si)
    $outDrain=$actor.StandardOutput.BaseStream.CopyToAsync([IO.Stream]::Null)
    $errDrain=$actor.StandardError.BaseStream.CopyToAsync([IO.Stream]::Null)
    $appPid=[uint32]$actor.Id;$birth=$actor.StartTime.ToFileTimeUtc()
    function Process-Bound {
        $actor.Refresh()
        Need (!$actor.HasExited -and [DtdOwnedPaceUi]::ExactProcessImage($actor.SafeHandle,$appPid,$birth,$exe))
    }
    $ed=[IntPtr]::Zero;$tid=[uint32]0;$audio=$false
    $timer=[Diagnostics.Stopwatch]::StartNew()
    do{
        Process-Bound
        $ed=[DtdPublicWindow]::FindEditor($appPid)
        if($ed -ne [IntPtr]::Zero){
            $tid=[DtdOwnedPaceUi]::UniqueEditorThread($ed,$appPid)
            if($tid -and [DtdOwnedPaceUi]::OwnedDialogs($ed,$appPid,$tid) -eq 0){break}
            if($tid -and !$audio -and [DtdOwnedPaceUi]::OwnedDialogs($ed,$appPid,$tid) -eq 1){$audio=[DtdPublicWindow]::AcknowledgeNoAudio($appPid)}
        }
        Start-Sleep -Milliseconds 30
    }while($timer.ElapsedMilliseconds -lt 10000)
    Need ($ed -ne [IntPtr]::Zero -and $tid -ne 0)
    function Editor-Bound {
        Process-Bound
        Need ([DtdPublicWindow]::FindEditor($appPid) -eq $ed -and [DtdOwnedPaceUi]::Foreground($ed,$appPid,$tid) -and
              [DtdOwnedPaceUi]::OwnedDialogs($ed,$appPid,$tid) -eq 0)
    }
    $null=[DtdPublicWindow]::ShowWindowAsync($ed,9)
    $null=[DtdPublicWindow]::SetForegroundWindow($ed)
    Start-Sleep -Milliseconds 300
    Editor-Bound
    function Green-Proof {
        Editor-Bound
        $r=[DtdPublicWindow+R]::new();$pos=[DtdPublicWindow+P]::new()
        Need ([DtdPublicWindow]::GetClientRect($ed,[ref]$r) -and [DtdPublicWindow]::ClientToScreen($ed,[ref]$pos))
        $w=$r.Right-$r.Left;$h=$r.Bottom-$r.Top
        Need ($w -ge 640 -and $h -ge 440)
        $x=$pos.X+[int]($w*.29);$y=$pos.Y+[int]($h*.18)
        $cw=[int]($w*.60);$ch=[int]($h*.49)
        $area=[Drawing.Rectangle]::new($x,$y,$cw,$ch)
        Need ([Windows.Forms.Screen]::FromHandle($ed).Bounds.Contains($area))
        $b=[Drawing.Bitmap]::new($cw,$ch)
        try{
            $g=[Drawing.Graphics]::FromImage($b)
            try{$g.CopyFromScreen($x,$y,0,0,$area.Size)}finally{$g.Dispose()}
            $hits=0;$xmin=$cw;$ymin=$ch;$xmax=0;$ymax=0
            for($yy=0;$yy -lt $ch;$yy+=3){
                for($xx=0;$xx -lt $cw;$xx+=3){
                    $c=$b.GetPixel($xx,$yy)
                    if($c.G -ge 70 -and [int]$c.G-$c.R -ge 28 -and [int]$c.G-$c.B -ge 16){
                        $hits++;$xmin=[Math]::Min($xmin,$xx);$xmax=[Math]::Max($xmax,$xx)
                        $ymin=[Math]::Min($ymin,$yy);$ymax=[Math]::Max($ymax,$yy)
                    }
                }
            }
        }finally{$b.Dispose()}
        Editor-Bound
        return [ordered]@{hits=$hits;width=$xmax-$xmin;height=$ymax-$ymin;roi=@($x,$y,$cw,$ch) -join ':'}
    }
    $phase='empty_baseline'
    $blank=Green-Proof
    Need ($blank.hits -le 20)
    $phase='ordinary_stock_picker'
    Need ([DtdPublicWindow]::OpenModelPicker($ed,$appPid))
    $timer.Restart();$picker=[IntPtr]::Zero
    do{
        Process-Bound
        $picker=[DtdPublicWindow]::FindModelPicker($ed,$appPid)
        if($picker -ne [IntPtr]::Zero){break}
        Start-Sleep -Milliseconds 30
    }while($timer.ElapsedMilliseconds -lt 6000)
    Need ($picker -ne [IntPtr]::Zero -and [DtdOwnedPaceUi]::Picker($picker,$ed,$appPid,$tid))
    Start-Sleep -Milliseconds 450
    Need ([DtdOwnedPaceUi]::Picker($picker,$ed,$appPid,$tid))
    [DtdPublicWindow]::SubmitModelPicker($ed,$appPid,$picker,$grid)
    $confirmed=$false;$timer.Restart()
    do{
        Process-Bound
        if([DtdPublicWindow]::FindModelPicker($ed,$appPid) -eq [IntPtr]::Zero -and
           [DtdOwnedPaceUi]::OwnedDialogs($ed,$appPid,$tid) -eq 1 -and !$confirmed){
            $confirmed=[DtdPublicWindow]::ConfirmFixtureDialog($appPid,'DTD-owned CPU fixture')
        }
        if($confirmed -and [DtdOwnedPaceUi]::OwnedDialogs($ed,$appPid,$tid) -eq 0){break}
        Start-Sleep -Milliseconds 45
    }while($timer.ElapsedMilliseconds -lt 12000)
    Need $confirmed
    Editor-Bound
    $phase='visible_owned_model'
    Start-Sleep -Milliseconds 350
    $a=Green-Proof
    Start-Sleep -Milliseconds 350
    $b=Green-Proof
    Need ($a.roi -ceq $blank.roi -and $b.roi -ceq $blank.roi -and
          $a.hits -ge 80 -and $b.hits -ge 80 -and
          $a.width -ge 24 -and $a.height -ge 24 -and $b.width -ge 24 -and $b.height -ge 24 -and
          [Math]::Abs($a.hits-$b.hits) -le [Math]::Max(10,.05*[Math]::Max($a.hits,$b.hits)))
    $phase='stock_quiet'
    $r=Invoke-DtdOwnedStopWindow -Actor $actor -Editor $ed -Exe $exe -PeSha $ExpectedPeSha -Grid $grid -Scope $scope -Bridge $Bridge -BridgeSha $BridgeSha -Decoder $Decoder -DecoderSha $DecoderSha -QuietProof $QuietProof -QuietProofSha $QuietProofSha -AllowedMenuLabel $AllowedMenuLabel -EnableDiagnosticMenu299:$EnableDiagnosticMenu299 -VerifiedStockSetupFromOwnedCaller
    if($r.status -ceq 'owned_stop_native_zero_qualified'){
        Need ($outDrain.Wait(1500) -and $errDrain.Wait(1500))
        foreach($entry in $manifest.files){CheckFile (Join-Path $bin $entry.path) $entry.sha256}
    }
    $r | ConvertTo-Json -Compress
    if($r.status -cne 'owned_stop_native_zero_qualified'){exit 2}
} catch {
    [ordered]@{status='owned_stop_not_qualified';phase=$phase;cpu=$null;actual_display_fps=$null} | ConvertTo-Json -Compress
    exit 2
} finally {
    # Forced cleanup is never success, and only targets the process handle we opened here.
    if($null -ne $actor){
        try{if(!$actor.HasExited){$actor.Kill();$null=$actor.WaitForExit(4000)}}catch{}
        finally{$actor.Dispose()}
    }
    if($null -ne $root){Remove-Item -LiteralPath $root -Force -Recurse -ErrorAction SilentlyContinue}
}
