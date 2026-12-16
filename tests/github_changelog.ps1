$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$writer = Join-Path $repoRoot 'scripts/github-release-notes.ps1'
$work = Join-Path ([IO.Path]::GetTempPath()) ('dyni-history-' + [guid]::NewGuid().ToString('N'))
$params = @{
    Repository = 'Antrakt92/Do-You-Need-It-'
    Commit = 'a' * 40
    OutputPath = Join-Path $work 'release-notes.md'
}

# Like recovery, run the trusted writer against a different checkout.
$null = New-Item -ItemType Directory -Path $work
Push-Location $work
try {
    foreach ($flavor in 'Retail', 'Forever') {
        $name = if ($flavor -eq 'Forever') { 'CHANGELOG-FOREVER.md' } else { 'CHANGELOG.md' }
        $source = Join-Path $work $name
        $intro = "# $flavor`n`n## Unreleased`n`n- Draft`n`n"
        $today = "## 2.0.0 - 10-Dec-2026 — $flavor`n`n- Updated.`n`n## 1.2.4 - 10-Dec-2026`n`n- Earlier today.`n"
        $exact = $today.PadRight(124999, 'a') + "`n"
        [IO.File]::WriteAllText($source, $intro + $exact)
        $actual = & $writer @params -Flavor $flavor -Notes $exact
        if (![string]::Equals($actual, $exact, [StringComparison]::Ordinal)) {
            throw "$flavor changed a complete history at the GitHub limit"
        }

        # The first entry of 09-Nov would fit alone. Omit the entire day.
        $recent = $today + "`n## 1.2.3 - 10-Nov-2026`n`n- " + ('a' * 118000) + "`n`n"
        $older = "## 1.2.2 - 09-Nov-2026`n`n- One`n`n## 1.2.1 - 09-Nov-2026`n`n- " + ('b' * 9000) + "`n"
        $full = ($intro + $recent + $older).Replace("`n", "`r`n")
        [IO.File]::WriteAllText($source, $full)
        $actual = & $writer @params -Flavor $flavor -Notes ($recent + $older)
        $url = "https://github.com/$($params.Repository)/blob/$($params.Commit)/${name}?plain=1#L19"
        $expected = $recent + "[Continue from 09-Nov-2026]($url)`n"
        if (![string]::Equals($actual, $expected, [StringComparison]::Ordinal) -or
            ![string]::Equals([IO.File]::ReadAllText($params.OutputPath), $expected, [StringComparison]::Ordinal) -or
            ![string]::Equals([IO.File]::ReadAllText($source), $full, [StringComparison]::Ordinal)) {
            throw "$flavor must link the first omitted day in the original file and leave it intact"
        }
        $failed = $false
        try { & $writer @params -Flavor $flavor -Notes $older } catch { $failed = $true }
        if (!$failed) { throw "$flavor accepted an incomplete marketplace history" }
        $draft = "<!--`n## 2.0.1 - 11-Dec-2026`n-->`n"
        $sample = "<!--`n~~~`n## 1.2.0 - 01-Dec-2026`n-->`n"
        $notes = $today + $sample + $older.PadRight(125000, 'x') + "`n"
        [IO.File]::WriteAllText($source, $intro + $draft + $notes)
        $actual = & $writer @params -Flavor $flavor -Notes $notes
        if (!$actual.Contains("-->`n`n[Continue from 09-Nov-2026]")) { throw "$flavor split a comment" }
    }

    $huge = $exact + "`n## 1.2.3 - 10-Dec-2026`n`n- More today.`n"
    [IO.File]::WriteAllText((Join-Path $work 'CHANGELOG.md'), $intro + $huge)
    $failed = $false
    try { & $writer @params -Flavor Retail -Notes $huge } catch { $failed = $true }
    if (!$failed) { throw 'A single oversized day must stop publication' }
} finally {
    Pop-Location
    foreach ($file in 'CHANGELOG.md', 'CHANGELOG-FOREVER.md', 'release-notes.md') {
        $path = Join-Path $work $file
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
    }
    Remove-Item -LiteralPath $work -Force
}
Write-Host 'GitHub release history checks passed.'
