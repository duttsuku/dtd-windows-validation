function Get-CoverageView($Window,[uint32]$PidOwned,[string]$SavePath='',[scriptblock]$AfterCapture=$null) {
    [CoverageWindow]::SetPixelCoordinates()
    $r=[CoverageWindow]::Viewport($Window,$PidOwned)
    if (![CoverageWindow]::OwnedCorners($r[0],$r[1],$r[2],$r[3],$PidOwned)) { throw 'Viewport coverage is obscured or clipped by the desktop.' }
    $bmp=[Drawing.Bitmap]::new($r[2],$r[3],[Drawing.Imaging.PixelFormat]::Format24bppRgb)
    try {
        $graphics=[Drawing.Graphics]::FromImage($bmp)
        try { $graphics.CopyFromScreen($r[0],$r[1],0,0,[Drawing.Size]::new($r[2],$r[3])) }
        finally { $graphics.Dispose() }
        if ($AfterCapture) { $null = & $AfterCapture }
        if ($SavePath) { $bmp.Save($SavePath,[Drawing.Imaging.ImageFormat]::Bmp) }
        $hits=0
        $sum=0.0
        $left=$r[2];$right=-1;$top=$r[3];$bottom=-1
        for ($y=2;$y -lt $r[3]-2;$y+=3) {
            for ($x=2;$x -lt $r[2]-2;$x+=3) {
                $p=$bmp.GetPixel($x,$y)
                if ($p.R -ge 80 -and $p.B -ge 70 -and $p.R-$p.G -ge 42 -and $p.B-$p.G -ge 35) {
                    ++$hits;$sum+=$x
                    $left=[Math]::Min($left,$x);$top=[Math]::Min($top,$y)
                    $right=[Math]::Max($right,$x);$bottom=[Math]::Max($bottom,$y)
                }
            }
        }
        if ($hits -lt 120 -or $left -lt 6 -or $top -lt 6 -or $right -gt $r[2]-7 -or $bottom -gt $r[3]-7) {
            throw 'Owned color missing, too small, or touching the viewport boundary.'
        }
        return @{x=$sum/$hits; hits=$hits; layout=($r -join ','); extent=(($r[2],$r[3]) -join ',')}
    } finally { $bmp.Dispose() }
}
