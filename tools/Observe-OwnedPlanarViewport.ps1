function Read-OwnedPlanarRgb {
    [CmdletBinding()]
    param([Parameter(Mandatory)][IntPtr]$Window)
    if (!$IsWindows -or $env:GITHUB_ACTIONS -cne 'true' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') {
        throw 'Only owned visible viewport on a disposable hosted runner is supported.'
    }
    $rect=[DtdPublicWindow+R]::new()
    $origin=[DtdPublicWindow+P]::new()
    if (![DtdPublicWindow]::GetClientRect($Window,[ref]$rect) -or ![DtdPublicWindow]::ClientToScreen($Window,[ref]$origin)) {
        throw 'Planar RGB: cannot locate owned viewport.'
    }
    $w=$rect.Right-$rect.Left; $h=$rect.Bottom-$rect.Top
    if ($w -lt 640 -or $h -lt 420 -or $w -gt 4096 -or $h -gt 4096) { throw 'Planar RGB: invalid viewport.' }
    $x=$origin.X+[int]($w*.30); $y=$origin.Y+[int]($h*.24)
    $size=[Drawing.Size]::new([int]($w*.42),[int]($h*.46))
    $fmt=[Drawing.Imaging.PixelFormat]::Format24bppRgb
    $image=[Drawing.Bitmap]::new($size.Width,$size.Height,$fmt)
    try {
        $canvas=[Drawing.Graphics]::FromImage($image)
        try {
            $q0=[Diagnostics.Stopwatch]::GetTimestamp()
            $canvas.CopyFromScreen($x,$y,0,0,$size,[Drawing.CopyPixelOperation]::SourceCopy)
            $q1=[Diagnostics.Stopwatch]::GetTimestamp()
        } finally { $canvas.Dispose() }
        $local=[Drawing.Rectangle]::new(0,0,$size.Width,$size.Height)
        $bits=$image.LockBits($local,[Drawing.Imaging.ImageLockMode]::ReadOnly,$fmt)
        try {
            $rowBytes=$size.Width*3
            $pixels=[byte[]]::new($rowBytes*$size.Height)
            for ($j=0;$j -lt $size.Height;$j++) {
                $address=[IntPtr]::Add($bits.Scan0,[int]($j*$bits.Stride))
                [Runtime.InteropServices.Marshal]::Copy($address,$pixels,$j*$rowBytes,$rowBytes)
            }
        } finally { $image.UnlockBits($bits) }
        $hits=0
        for ($j=0;$j -lt $size.Height;$j+=3) {
            for ($i=0;$i -lt $size.Width;$i+=3) {
                $b=($j*$size.Width+$i)*3
                $green=[int]$pixels[$b+1]
                if ($green -gt 105 -and ($green - [int]$pixels[$b+2]) -gt 80 -and ($green - [int]$pixels[$b]) -gt 48) { $hits++ }
            }
        }
        if ($hits -lt 120) { throw 'Planar RGB: expected teal model absent from central viewport.' }
        $hash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($pixels)).ToLowerInvariant()
        [pscustomobject]@{hash=$hash;w=$size.Width;h=$size.Height;begin_qpc=$q0;end_qpc=$q1}
    } finally { $image.Dispose() }
}
function Read-OwnedStablePlanarViewport {
    [CmdletBinding()]
    param([Parameter(Mandatory)][IntPtr]$Window)
    $a=Read-OwnedPlanarRgb -Window $Window
    Start-Sleep -Milliseconds 180
    $b=Read-OwnedPlanarRgb -Window $Window
    if ($a.hash -cne $b.hash -or $a.w -ne $b.w -or $a.h -ne $b.h) { throw 'Stationary owned viewport samples are not stable.' }
    $a
    $b
}
