param(
    [string]$InputPath = "data/pokemon_type_matchup_chart_ja.json",
    [string]$OutputPath = "data/pokemon_type_matchup_matrix_ja.json"
)

$ErrorActionPreference = "Stop"

$inputFullPath = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot "..\$InputPath"))
$outputFullPath = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot "..\$OutputPath"))
$source = Get-Content -LiteralPath $inputFullPath -Raw -Encoding UTF8 | ConvertFrom-Json
$types = @($source.metadata.types_order)

if ($types.Count -eq 0) {
    throw "metadata.types_order is empty."
}

$matrix = @()
foreach ($attackType in $types) {
    $attackRow = $source.attack_chart.PSObject.Properties[$attackType].Value
    if ($null -eq $attackRow) {
        throw "Missing attack type in attack_chart: '$attackType'."
    }

    $row = @()
    foreach ($defenseType in $types) {
        $property = $attackRow.PSObject.Properties[$defenseType]
        if ($null -eq $property) {
            throw "Missing matchup: attack '$attackType', defense '$defenseType'."
        }

        $value = [double]$property.Value
        if ($value -notin @(0.0, 0.5, 1.0, 2.0)) {
            throw "Unsupported multiplier '$value': attack '$attackType', defense '$defenseType'."
        }
        $row += $value
    }
    $matrix += ,$row
}

$typeIndex = [ordered]@{}
for ($index = 0; $index -lt $types.Count; $index++) {
    $typeIndex[$types[$index]] = $index
}

$result = [ordered]@{
    metadata = [ordered]@{
        schema_version = "2.0"
        language = "ja"
        source_file = [System.IO.Path]::GetFileName($inputFullPath)
        orientation = "matrix[attack_type_index][defense_type_index]"
        dual_type_rule = "matrix[attack][defense1] * matrix[attack][defense2]"
        multiplier_meaning = [ordered]@{
            "4" = "quadruple weakness (dual type only)"
            "2" = "weakness"
            "1" = "neutral"
            "0.5" = "resistance"
            "0.25" = "quarter resistance (dual type only)"
            "0" = "immunity"
        }
    }
    types = $types
    type_index = $typeIndex
    matrix = $matrix
}

$outputDirectory = [System.IO.Path]::GetDirectoryName($outputFullPath)
[System.IO.Directory]::CreateDirectory($outputDirectory) | Out-Null
$json = $result | ConvertTo-Json -Depth 10
[System.IO.File]::WriteAllText($outputFullPath, $json + [Environment]::NewLine, [System.Text.UTF8Encoding]::new($false))

Write-Host "Converted $($types.Count)x$($types.Count) type chart: $outputFullPath"
