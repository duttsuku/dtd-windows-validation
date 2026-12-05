# Do not print these functions' return values: they hold private addresses/files.
$script:DtdBinderNames=@('vcomp140.dll','d3d10warp.dll','d3d12warp.dll','d3d9.dll','d3d9on12.dll',
    'ntdll.dll','mikudancestudio.exe','dxgi.dll','d3d11.dll','d3d12.dll','kernelbase.dll','kernel32.dll')
function Close-DtdPrivateModuleBinder($Evidence) {
    if ($null -ne $Evidence) {
        foreach ($m in @($Evidence.Entries)) { if ($m.Hold) { $m.Hold.Dispose() } }
    }
}
function Open-DtdPrivateModuleBinder {
    [CmdletBinding()]
    param([Parameter(Mandatory)][Diagnostics.Process]$Editor,[Parameter(Mandatory)][long]$Birth,
        [Parameter(Mandatory)][string]$PinnedEditorSha,[Parameter(Mandatory)][string]$PrivateDir,
        [Parameter(Mandatory)][string]$CodeviewParser,[Parameter(Mandatory)][string]$ReadImageInstanceSource)
    $entries=[Collections.Generic.List[object]]::new()
    try {
        if (!$IsWindows -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted' -or $env:GITHUB_ACTIONS -cne 'true' -or
            $PinnedEditorSha -cnotmatch '^[a-fA-F0-9]{64}$') { return $null }
        $root=[IO.Path]::GetFullPath($env:RUNNER_TEMP)
        $dir=[IO.Path]::GetFullPath($PrivateDir)
        if (!$dir.StartsWith($root.TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase) -or
            ![IO.Directory]::Exists($dir) -or
            ([IO.File]::GetAttributes($dir) -band [IO.FileAttributes]::ReparsePoint)) { return $null }
        if (!('DtdModuleInstance' -as [type])) { Add-Type -Path $ReadImageInstanceSource -ErrorAction Stop }
        $Editor.Refresh()
        if ($Editor.HasExited -or $Editor.StartTime.ToFileTimeUtc() -ne $Birth) { return $null }
        $mods=@($Editor.Modules | Where-Object {$_.ModuleName.ToLowerInvariant() -cin $script:DtdBinderNames})
        if (!$mods.Count -or @($mods | ForEach-Object {$_.ModuleName.ToLowerInvariant()} | Sort-Object -Unique).Count -ne $mods.Count) { return $null }
        foreach ($m in $mods) {
            $name=$m.ModuleName.ToLowerInvariant()
            $p=[IO.Path]::GetFullPath($m.FileName)
            if ([IO.Path]::GetFileName($p) -ine $name -or
                ([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint)) { continue }
            $stream=[IO.File]::Open($p,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
            try {
                if ($stream.Length -lt 64 -or $stream.Length -gt 128MB -or
                    $m.ModuleMemorySize -le 0 -or $m.ModuleMemorySize -gt 128MB) { continue }
                $sha=(Get-FileHash -InputStream $stream -Algorithm SHA256).Hash.ToLowerInvariant()
                if ($name -eq 'mikudancestudio.exe') {
                    if ($sha -ine $PinnedEditorSha -or $p -ine $Editor.MainModule.FileName) { throw 'identity' }
                    $att='pinned_dtd'
                } else {
                    $sig=Get-AuthenticodeSignature -LiteralPath $p -ErrorAction Stop
                    if ($sig.Status -ne 'Valid' -or !$sig.SignerCertificate -or
                        $sig.SignerCertificate.GetNameInfo([Security.Cryptography.X509Certificates.X509NameType]::SimpleName,$false) -cnotin @('Microsoft Corporation','Microsoft Windows','Microsoft Windows Publisher')) { continue }
                    $att='microsoft_signed'
                }
                $v=Invoke-TraceNativeBounded -Exe ((Get-Command python -CommandType Application).Source) -Arguments @($CodeviewParser,$p)
                if ($v.Code -ne 0) { continue }
                $codeview=$v.Out | ConvertFrom-Json -ErrorAction Stop
                if ($codeview.exe_sha256 -cne $sha -or $codeview.image_bytes -ne $m.ModuleMemorySize) { continue }
                $cv=$codeview.pdb_guid_bytes+':'+$codeview.pdb_age
                try { $mapped=[DtdModuleInstance]::Codeview($Editor.Handle,$m.BaseAddress.ToInt64(),$m.ModuleMemorySize) }
                catch { continue }
                if ($mapped -cne $cv) { continue }
                $dst=Join-Path $dir ($name+'.pe')
                $copy=[IO.File]::Open($dst,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
                try { $stream.Position=0;$stream.CopyTo($copy) } finally { $copy.Dispose() }
                if ((Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash -ine $sha) { throw 'identity' }
                $entries.Add([pscustomobject]@{Name=$name;Base=$m.BaseAddress.ToInt64();Bytes=[long]$m.ModuleMemorySize;
                    Sha=$sha;Attestation=$att;Path=$p;Hold=$stream;CodeView=$cv})
                $stream=$null
            } finally { if ($null -ne $stream) { $stream.Dispose() } }
        }
        # Candidate process identity is verified separately. Do not make a release EXE
        # without CodeView invalidate independently identified OS image instances.
        if (!$entries.Count) { throw 'identity' }
        if ((Get-FileHash -LiteralPath $Editor.MainModule.FileName).Hash -ine $PinnedEditorSha) { throw 'identity' }
        return [pscustomobject]@{Entries=$entries;Editor=$Editor;Birth=$Birth}
    } catch {
        foreach ($m in $entries) { $m.Hold.Dispose() }
        return $null
    }
}
function Confirm-DtdPrivateModuleBinder {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Evidence)
    try {
        $p=$Evidence.Editor
        $p.Refresh()
        if ($p.HasExited -or $p.StartTime.ToFileTimeUtc() -ne $Evidence.Birth) { return $null }
        $mods=@($p.Modules)
        return @(foreach ($a in $Evidence.Entries) {
            $m=@($mods | Where-Object {$_.ModuleName -ieq $a.Name})
            if ($m.Count -ne 1 -or $m[0].BaseAddress.ToInt64() -ne $a.Base -or
                $m[0].ModuleMemorySize -ne $a.Bytes -or [IO.Path]::GetFullPath($m[0].FileName) -ine $a.Path) { throw 'identity' }
            if ([DtdModuleInstance]::Codeview($p.Handle,$a.Base,[int]$a.Bytes) -cne $a.CodeView) { throw 'identity' }
            $a.Hold.Position=0
            if ((Get-FileHash -InputStream $a.Hold -Algorithm SHA256).Hash -ine $a.Sha) { throw 'identity' }
            [ordered]@{image=$a.Name;attestation=$a.Attestation;before=@($a.Base,$a.Bytes,$a.Sha);
                after=@($a.Base,$a.Bytes,$a.Sha);pe_key=$a.Name;load=$null;unloaded=$null}
        })
    } catch { return $null }
}
