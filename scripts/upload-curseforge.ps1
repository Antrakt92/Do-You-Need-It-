param(
    [ValidateSet("Retail", "Forever")][string]$Flavor = "Retail",
    [string]$GameVersionsJson = "",
    [int]$ProjectId = 0,
    [string]$ZipPath = "",
    [string]$DisplayName = "",
    [string[]]$GameVersionNames = @(),
    [ValidateSet("alpha", "beta", "release")]
    [string]$ReleaseType = "release",
    [switch]$ManualRelease,
    [string]$ChangelogPath = "CHANGELOG.md",
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
$addonName = "DoYouNeedIt"
$tocName = if ($Flavor -eq "Forever") { "DoYouNeedIt_Forever.toc" } else { "$addonName.toc" }
$tocPath = Join-Path $repoRoot $tocName
if ($Flavor -eq "Forever") {
    $ReleaseType = "beta"
    if ($ChangelogPath -eq "CHANGELOG.md") { $ChangelogPath = "CHANGELOG-FOREVER.md" }
}

function Get-TocField {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    $pattern = "(?m)^##\s*$([regex]::Escape($Name)):\s*(.+?)\s*$"
    $text = Get-Content -LiteralPath $tocPath -Raw
    if ($text -match $pattern) {
        return $Matches[1]
    }
    return $null
}

function Convert-InterfaceToGameVersionName {
    param(
        [Parameter(Mandatory = $true)]
        [string]$InterfaceValue
    )

    $clean = $InterfaceValue.Trim()
    if ($clean -notmatch '^\d{6}$') {
        throw "Unsupported WoW Interface value '$InterfaceValue'. Pass -GameVersionNames explicitly."
    }

    $major = [int]$clean.Substring(0, 2)
    $minor = [int]$clean.Substring(2, 2)
    $patch = [int]$clean.Substring(4, 2)
    return "$major.$minor.$patch"
}

function Get-ReleaseChangelog {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [Parameter(Mandatory = $true)]
        [string]$Version
    )

    $resolvedPath = if ([System.IO.Path]::IsPathRooted($Path)) {
        $Path
    }
    else {
        Join-Path $repoRoot $Path
    }

    if (-not (Test-Path -LiteralPath $resolvedPath -PathType Leaf)) {
        throw "Missing changelog: $resolvedPath"
    }

    $text = (Get-Content -LiteralPath $resolvedPath -Raw -Encoding UTF8) -replace "`r`n?", "`n"
    $headings = @([regex]::Matches($text, '(?m)^##[ \t]+([^\n]+)'))
    $hasUnreleased = $headings.Count -gt 0 -and $headings[0].Groups[1].Value.Trim() -ceq 'Unreleased'
    $firstRelease = if ($hasUnreleased) { 1 } else { 0 }
    if ($headings.Count -le $firstRelease -or
        $headings[$firstRelease].Groups[1].Value -notmatch "^$([regex]::Escape($Version))(\s|$)") {
        throw "Top changelog release must match version $Version in $resolvedPath"
    }
    # Keep every released entry while excluding any future Unreleased copy.
    $entryStart = $headings[$firstRelease].Index
    return $text.Substring($entryStart).Trim() + "`n"

}

function Resolve-UploadZip {
    param(
        [string]$RequestedPath,
        [string]$Version
    )

    if ($RequestedPath) {
        $path = if ([System.IO.Path]::IsPathRooted($RequestedPath)) {
            $RequestedPath
        }
        else {
            Join-Path $repoRoot $RequestedPath
        }
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw "Zip file does not exist: $path"
        }
        return (Resolve-Path -LiteralPath $path).Path
    }

    $zipName = if ($Flavor -eq "Forever") { "$addonName-$Version-Forever-beta.zip" } else { "$addonName-$Version.zip" }
    $defaultZip = Join-Path $repoRoot "dist\$zipName"
    & (Join-Path $repoRoot "scripts\package.ps1") -Flavor $Flavor | Write-Host
    if (-not (Test-Path -LiteralPath $defaultZip -PathType Leaf)) {
        throw "Expected package was not created: $defaultZip"
    }
    return (Resolve-Path -LiteralPath $defaultZip).Path
}

if (-not (Test-Path -LiteralPath $tocPath -PathType Leaf)) {
    throw "Missing addon TOC: $tocPath"
}

$version = Get-TocField -Name "Version"
if (-not $version) {
    throw "Could not read ## Version from $tocPath"
}

if (-not $ProjectId) {
    $projectIdText = Get-TocField -Name "X-Curse-Project-ID"
    if (-not $projectIdText -or $projectIdText -notmatch '^\d+$') {
        throw "Missing numeric ## X-Curse-Project-ID in $tocPath or -ProjectId parameter."
    }
    $ProjectId = [int]$projectIdText
}

if (-not $DisplayName) {
    $DisplayName = if ($Flavor -eq "Forever") { "$addonName $version — Forever Beta" } else { "$addonName $version" }
}

if ($Flavor -eq "Forever") {
    if ((Get-TocField -Name "Interface") -cne "16001" -or
        (Get-TocField -Name "X-DoYouNeedIt-Flavor") -cne "forever" -or
        ($GameVersionNames.Count -gt 0 -and ($GameVersionNames -join ",") -cne "1.60.1")) {
        throw "Forever upload requires Interface 16001 and exact game version 1.60.1"
    }
    $GameVersionNames = @("1.60.1")
}
if ($GameVersionNames.Count -eq 0) {
    $interfaceText = Get-TocField -Name "Interface"
    if (-not $interfaceText) {
        throw "Could not read ## Interface from $tocPath. Pass -GameVersionNames explicitly."
    }
    $GameVersionNames = @(
        $interfaceText -split ',' |
            ForEach-Object { Convert-InterfaceToGameVersionName $_ }
    )
}

$resolvedZipPath = Resolve-UploadZip -RequestedPath $ZipPath -Version $version
& (Join-Path $PSScriptRoot "check-package.ps1") -ZipPath $resolvedZipPath -Flavor $Flavor
$changelog = Get-ReleaseChangelog -Path $ChangelogPath -Version $version

$metadata = [ordered]@{
    changelog = $changelog
    changelogType = "markdown"
    displayName = $DisplayName
    gameVersionNames = @($GameVersionNames)
    releaseType = $ReleaseType
    isMarkedForManualRelease = [bool]$ManualRelease
    relations = @{
        projects = @(@{
            slug = 'antrakt-fonts'
            projectID = 1783613
            type = 'requiredDependency'
        })
    }
}
function Resolve-ForeverVersionId {
    param([string]$Json)
    $versions = @($Json | ConvertFrom-Json | Where-Object { $_.name -ceq '1.60.1' -and $_.gameVersionTypeID -eq 88568 })
    if ($versions.Count -ne 1 -or $versions[0].id -isnot [long] -and $versions[0].id -isnot [int] -or $versions[0].id -le 0) {
        throw 'CurseForge must expose exactly one numeric Forever 1.60.1 version in gameVersionTypeID 88568'
    }
    return [int]$versions[0].id
}
if ($Flavor -eq 'Forever' -and $GameVersionsJson) {
    if (-not $DryRun) { throw 'GameVersionsJson is a dry-run fixture only' }
    $metadata.Remove('gameVersionNames')
    $metadata.gameVersions = @(Resolve-ForeverVersionId $GameVersionsJson)
}
$metadataJson = $metadata | ConvertTo-Json -Depth 10 -Compress

if ($DryRun) {
    [pscustomobject]@{
        ProjectId = $ProjectId
        ExpectedGameVersionTypeId = $(if ($Flavor -eq "Forever") { 88568 } else { 517 })
        ZipPath = $resolvedZipPath
        Metadata = $metadata
    } | ConvertTo-Json -Depth 10
    return
}

$token = $env:CURSEFORGE_API_TOKEN
if ([string]::IsNullOrWhiteSpace($token)) {
    $token = $env:CF_API_KEY
}
if ([string]::IsNullOrWhiteSpace($token)) {
    throw "Set CURSEFORGE_API_TOKEN (or CF_API_KEY) before uploading to CurseForge."
}

if ($Flavor -eq 'Forever') {
    # Resolve the exact flavor, not merely a similarly named game version.
    $versions = Invoke-RestMethod -Uri 'https://wow.curseforge.com/api/game/wow/versions' -MaximumRedirection 0 `
        -Headers @{ 'X-Api-Token' = $token }
    $metadata.Remove('gameVersionNames')
    $metadata.gameVersions = @(Resolve-ForeverVersionId (ConvertTo-Json -InputObject @($versions) -Depth 10))
    $metadataJson = $metadata | ConvertTo-Json -Depth 10 -Compress
}

Add-Type -AssemblyName System.Net.Http

$handler = [System.Net.Http.HttpClientHandler]::new()
$handler.AllowAutoRedirect = $false
$client = [System.Net.Http.HttpClient]::new($handler)
$form = [System.Net.Http.MultipartFormDataContent]::new()
$stream = $null
try {
    $client.DefaultRequestHeaders.Add("X-Api-Token", $token)

    $metadataContent = [System.Net.Http.StringContent]::new(
        $metadataJson,
        [System.Text.Encoding]::UTF8,
        "application/json"
    )
    $form.Add($metadataContent, "metadata")

    $stream = [System.IO.File]::OpenRead($resolvedZipPath)
    $fileContent = [System.Net.Http.StreamContent]::new($stream)
    $fileContent.Headers.ContentType = [System.Net.Http.Headers.MediaTypeHeaderValue]::Parse("application/zip")
    $form.Add($fileContent, "file", [System.IO.Path]::GetFileName($resolvedZipPath))

    $uri = "https://www.curseforge.com/api/projects/$ProjectId/upload-file"
    $response = $client.PostAsync($uri, $form).GetAwaiter().GetResult()
    $body = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
    if (-not $response.IsSuccessStatusCode) {
        throw "CurseForge upload failed with HTTP $([int]$response.StatusCode) $($response.ReasonPhrase): $body"
    }
    & (Join-Path $PSScriptRoot 'check-curseforge-receipt.ps1') -Body $body

    Write-Host "CurseForge upload accepted for project $ProjectId."
    Write-Output $body
}
finally {
    if ($stream) {
        $stream.Dispose()
    }
    $form.Dispose()
    $client.Dispose()
}
