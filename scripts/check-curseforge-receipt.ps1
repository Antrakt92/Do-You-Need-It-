param([AllowEmptyString()][string]$Body)

$ErrorActionPreference = 'Stop'
try {
    $receipt = [System.Text.Json.JsonDocument]::Parse($Body)
}
catch {
    $receipt = $null
}
try {
    $ids = @(if ($null -ne $receipt -and $receipt.RootElement.ValueKind -eq 'Object') {
        $receipt.RootElement.EnumerateObject() | Where-Object { $_.Name -ceq 'id' }
    })
    $fileId = [long]0
    if ($ids.Count -eq 1 -and $ids[0].Value.ValueKind -eq 'Number' -and
        $ids[0].Value.TryGetInt64([ref]$fileId) -and $fileId -gt 0) {
        return
    }
    throw 'CurseForge returned success without a valid file ID. Verify the file in CurseForge before retrying.'
}
finally {
    if ($null -ne $receipt) { $receipt.Dispose() }
}
