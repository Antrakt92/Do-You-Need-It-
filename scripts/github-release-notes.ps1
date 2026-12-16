param(
    [Parameter(Mandatory)][ValidateSet('Retail', 'Forever')][string]$Flavor,
    [Parameter(Mandatory)][string]$Repository,
    [Parameter(Mandatory)][string]$Commit,
    [Parameter(Mandatory)][string]$Notes,
    [Parameter(Mandatory)][string]$OutputPath
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'github-changelog.ps1')

# During recovery the writer comes from the workflow checkout, but the history
# and line numbers must come from the tagged checkout in the working directory.
$path = if ($Flavor -eq 'Forever') { 'CHANGELOG-FOREVER.md' } else { 'CHANGELOG.md' }
$source = ((Get-Content -LiteralPath $path -Raw -Encoding UTF8) -replace "`r`n?", "`n").TrimEnd() + "`n"
$headings = @(Get-ChangelogHeadings $source -AllowInitialDraft)
$first = $headings[0]
if (!$first -or $first.Groups['title'].Value -notmatch '^\d+\.\d+\.\d+\b' -or
    ![string]::Equals($source.Substring($first.Index), $Notes, [StringComparison]::Ordinal)) {
    throw "Marketplace notes must match the complete released history in $path"
}
$offset = [regex]::Matches($source.Substring(0, $first.Index), '\n').Count
$body = Get-GitHubChangelog -Notes $Notes -Repository $Repository -Commit $Commit -ChangelogPath $path -LineOffset $offset
[IO.File]::WriteAllText($OutputPath, $body, [Text.UTF8Encoding]::new($false))
return $body
