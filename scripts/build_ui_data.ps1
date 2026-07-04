param(
    [string]$InputPath = "data/pokemon_pair_complementarity_all.json",
    [string]$OutputPath = "data/pokemon_pair_complementarity_ui.json"
)

$ErrorActionPreference = "Stop"
$root = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot ".."))
$inputFullPath = [System.IO.Path]::GetFullPath((Join-Path $root $InputPath))
$outputFullPath = [System.IO.Path]::GetFullPath((Join-Path $root $OutputPath))
$source = Get-Content -LiteralPath $inputFullPath -Raw -Encoding UTF8 | ConvertFrom-Json

$pokemonById = [ordered]@{}
$byPokemon = [ordered]@{}
$compactPairs = [System.Collections.Generic.List[object]]::new()

for ($index = 0; $index -lt $source.pairs.Count; $index++) {
    $pair = $source.pairs[$index]
    $left = $pair.pokemon[0]
    $right = $pair.pokemon[1]
    foreach ($pokemon in @($left, $right)) {
        if (-not $pokemonById.Contains($pokemon.pokemon_id)) {
            $pokemonById[$pokemon.pokemon_id] = [ordered]@{
                id = $pokemon.pokemon_id
                rank = $pokemon.source_rank
                name = $pokemon.name
                form = $pokemon.form
                mega = $pokemon.is_mega
                types = @($pokemon.types)
            }
            $byPokemon[$pokemon.pokemon_id] = [System.Collections.Generic.List[int]]::new()
        }
    }

    $leftProfile = $pair.selected_profiles | Where-Object { $_.pokemon_id -eq $left.pokemon_id } | Select-Object -First 1
    $rightProfile = $pair.selected_profiles | Where-Object { $_.pokemon_id -eq $right.pokemon_id } | Select-Object -First 1
    $compactPairs.Add([ordered]@{
        id = $pair.pair_id
        rank = $pair.rank
        score = $pair.score
        left = $left.pokemon_id
        right = $right.pokemon_id
        left_ability = $leftProfile.ability.name
        right_ability = $rightProfile.ability.name
        shared = @($pair.metrics.shared_weaknesses)
        severe = @($pair.metrics.shared_severe_weaknesses)
        covered = @($pair.metrics.covered_weaknesses)
        covered_by_immunity = @($pair.metrics.covered_by_immunity)
        safe = @($pair.metrics.safe_switch_types)
        unsafe = @($source.metadata.attack_types | Where-Object { $_ -notin $pair.metrics.safe_switch_types })
        safe_count = $pair.metrics.safe_switch_type_count
        stable_count = $pair.metrics.both_neutral_or_better_count
        immunities = @($pair.metrics.immunity_types)
    })
    $byPokemon[$left.pokemon_id].Add($index)
    $byPokemon[$right.pokemon_id].Add($index)
}

$pokemon = @($pokemonById.GetEnumerator() | ForEach-Object { $_.Value } | Sort-Object `
    @{ Expression = { [int]$_.rank }; Descending = $false },
    @{ Expression = { [bool]$_.mega }; Descending = $false },
    @{ Expression = { $_.name }; Descending = $false })
$indexOutput = [ordered]@{}
foreach ($item in $pokemon) { $indexOutput[$item.id] = $byPokemon[$item.id].ToArray() }

$result = [ordered]@{
    metadata = [ordered]@{
        schema_version = "1.0"
        pokemon_count = $pokemon.Count
        pair_count = $compactPairs.Count
        pair_reference = "by_pokemon values are zero-based indexes into pairs"
    }
    pokemon = $pokemon
    pairs = $compactPairs.ToArray()
    by_pokemon = $indexOutput
}

[System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($outputFullPath)) | Out-Null
$json = $result | ConvertTo-Json -Depth 12 -Compress
[System.IO.File]::WriteAllText($outputFullPath, $json + [Environment]::NewLine, [System.Text.UTF8Encoding]::new($false))
Write-Host "Built UI data: $($pokemon.Count) Pokemon, $($compactPairs.Count) pairs."
