param(
    [string]$InputPath = "data/top200_pokemon_types_defense_profiles_with_megas.json",
    [string]$AllPairsOutputPath = "data/pokemon_pair_complementarity_all.json",
    [string]$ByPokemonOutputPath = "data/pokemon_pair_complementarity_by_pokemon.json"
)

$ErrorActionPreference = "Stop"
$root = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot ".."))

function Resolve-ProjectPath([string]$Path) {
    if ([System.IO.Path]::IsPathRooted($Path)) { return [System.IO.Path]::GetFullPath($Path) }
    return [System.IO.Path]::GetFullPath((Join-Path $root $Path))
}

function Write-JsonFile([object]$Value, [string]$Path, [int]$Depth = 20) {
    $fullPath = Resolve-ProjectPath $Path
    [System.IO.Directory]::CreateDirectory([System.IO.Path]::GetDirectoryName($fullPath)) | Out-Null
    $json = $Value | ConvertTo-Json -Depth $Depth -Compress
    [System.IO.File]::WriteAllText($fullPath, $json + [Environment]::NewLine, [System.Text.UTF8Encoding]::new($false))
}

function Get-DefenseValue([double]$Multiplier) {
    if ($Multiplier -eq 0.0) { return 3.0 }
    if ($Multiplier -gt 0.0) { return -[Math]::Log($Multiplier, 2.0) }
    throw "Multiplier must not be negative: $Multiplier"
}

function Get-PokemonSummary([object]$Pokemon) {
    return [ordered]@{
        pokemon_id = $Pokemon.pokemon_id
        source_rank = $Pokemon.source_rank
        name = $Pokemon.name
        form = $Pokemon.form
        is_mega = $Pokemon.is_mega
        types = @($Pokemon.types)
    }
}

function Measure-ProfilePair([object]$Left, [object]$Right, [string[]]$Types) {
    $score = 0.0
    $sharedWeaknesses = [System.Collections.Generic.List[string]]::new()
    $sharedSevereWeaknesses = [System.Collections.Generic.List[string]]::new()
    $coveredWeaknesses = [System.Collections.Generic.List[string]]::new()
    $coveredByImmunity = [System.Collections.Generic.List[string]]::new()
    $safeSwitchTypes = [System.Collections.Generic.List[string]]::new()
    $bothNeutralOrBetter = [System.Collections.Generic.List[string]]::new()
    $immunityTypes = [System.Collections.Generic.List[string]]::new()

    for ($typeIndex = 0; $typeIndex -lt $Types.Count; $typeIndex++) {
        $type = $Types[$typeIndex]
        $leftMultiplier = [double]$Left.multipliers[$typeIndex]
        $rightMultiplier = [double]$Right.multipliers[$typeIndex]
        $leftValue = Get-DefenseValue $leftMultiplier
        $rightValue = Get-DefenseValue $rightMultiplier
        $best = [Math]::Max($leftValue, $rightValue)
        $worst = [Math]::Min($leftValue, $rightValue)
        $penalty = 0.0

        if ($leftMultiplier -gt 1.0 -and $rightMultiplier -gt 1.0) {
            $sharedWeaknesses.Add($type)
            if ($leftMultiplier -ge 4.0 -or $rightMultiplier -ge 4.0) {
                $penalty = 2.5
                $sharedSevereWeaknesses.Add($type)
            } else {
                $penalty = 1.5
            }
        }

        $covered = (($leftMultiplier -gt 1.0 -and $rightMultiplier -le 0.5) -or
                    ($rightMultiplier -gt 1.0 -and $leftMultiplier -le 0.5))
        if ($covered) { $coveredWeaknesses.Add($type) }
        if (($leftMultiplier -gt 1.0 -and $rightMultiplier -eq 0.0) -or
            ($rightMultiplier -gt 1.0 -and $leftMultiplier -eq 0.0)) {
            $coveredByImmunity.Add($type)
        }
        if ([Math]::Min($leftMultiplier, $rightMultiplier) -le 0.5) { $safeSwitchTypes.Add($type) }
        if ([Math]::Max($leftMultiplier, $rightMultiplier) -le 1.0) { $bothNeutralOrBetter.Add($type) }
        if ($leftMultiplier -eq 0.0 -or $rightMultiplier -eq 0.0) { $immunityTypes.Add($type) }

        $typeScore = 0.75 * $best + 0.25 * $worst - $penalty
        $score += $typeScore
    }

    return [pscustomobject]@{
        score = $score
        left_profile_id = $Left.profile_id
        left_ability = $Left.ability
        right_profile_id = $Right.profile_id
        right_ability = $Right.ability
        shared_weaknesses = @($sharedWeaknesses)
        shared_severe_weaknesses = @($sharedSevereWeaknesses)
        covered_weaknesses = @($coveredWeaknesses)
        covered_by_immunity = @($coveredByImmunity)
        safe_switch_types = @($safeSwitchTypes)
        both_neutral_or_better = @($bothNeutralOrBetter)
        immunity_types = @($immunityTypes)
    }
}

$inputFullPath = Resolve-ProjectPath $InputPath
$source = Get-Content -LiteralPath $inputFullPath -Raw -Encoding UTF8 | ConvertFrom-Json
$types = @($source.entries[0].pokemon[0].defense_profiles[0].multipliers.PSObject.Properties.Name)
$pokemonList = [System.Collections.Generic.List[object]]::new()
$idNumber = 0

foreach ($entry in $source.entries) {
    foreach ($pokemon in $entry.pokemon) {
        $idNumber++
        $profiles = @($pokemon.defense_profiles | Where-Object { $_.profile_id -ne "type_only" })
        if ($profiles.Count -eq 0) { $profiles = @($pokemon.defense_profiles | Where-Object { $_.profile_id -eq "type_only" }) }

        $numericProfiles = [System.Collections.Generic.List[object]]::new()
        foreach ($profile in $profiles) {
            $values = [System.Collections.Generic.List[double]]::new()
            foreach ($type in $types) {
                $property = $profile.multipliers.PSObject.Properties[$type]
                if ($null -eq $property) { throw "Missing multiplier for '$($pokemon.name)' / '$($profile.profile_id)' / '$type'." }
                $values.Add([double]$property.Value)
            }
            $numericProfiles.Add([pscustomobject]@{
                profile_id = $profile.profile_id
                ability = $profile.ability_assumption
                multipliers = $values.ToArray()
            })
        }

        $pokemonList.Add([pscustomobject]@{
            pokemon_id = "pokemon-{0:d4}" -f $idNumber
            source_rank = [int]$entry.rank
            name = $pokemon.name
            form = $pokemon.form
            is_mega = [bool]$pokemon.is_mega
            types = @($pokemon.types)
            profiles = $numericProfiles.ToArray()
        })
    }
}

$pairs = [System.Collections.Generic.List[object]]::new()
for ($leftIndex = 0; $leftIndex -lt $pokemonList.Count; $leftIndex++) {
    $left = $pokemonList[$leftIndex]
    for ($rightIndex = $leftIndex + 1; $rightIndex -lt $pokemonList.Count; $rightIndex++) {
        $right = $pokemonList[$rightIndex]
        $best = $null
        foreach ($leftProfile in $left.profiles) {
            foreach ($rightProfile in $right.profiles) {
                $candidate = Measure-ProfilePair $leftProfile $rightProfile $types
                if ($null -eq $best -or $candidate.score -gt $best.score) { $best = $candidate }
            }
        }

        $pairs.Add([pscustomobject][ordered]@{
            pair_id = "$($left.pokemon_id)__$($right.pokemon_id)"
            score = $best.score
            pokemon = @((Get-PokemonSummary $left), (Get-PokemonSummary $right))
            selected_profiles = @(
                [ordered]@{ pokemon_id = $left.pokemon_id; profile_id = $best.left_profile_id; ability = $best.left_ability },
                [ordered]@{ pokemon_id = $right.pokemon_id; profile_id = $best.right_profile_id; ability = $best.right_ability }
            )
            metrics = [ordered]@{
                shared_weakness_count = $best.shared_weaknesses.Count
                shared_weaknesses = $best.shared_weaknesses
                shared_severe_weakness_count = $best.shared_severe_weaknesses.Count
                shared_severe_weaknesses = $best.shared_severe_weaknesses
                covered_weakness_count = $best.covered_weaknesses.Count
                covered_weaknesses = $best.covered_weaknesses
                covered_by_immunity_count = $best.covered_by_immunity.Count
                covered_by_immunity = $best.covered_by_immunity
                safe_switch_type_count = $best.safe_switch_types.Count
                safe_switch_types = $best.safe_switch_types
                both_neutral_or_better_count = $best.both_neutral_or_better.Count
                both_neutral_or_better = $best.both_neutral_or_better
                immunity_type_count = $best.immunity_types.Count
                immunity_types = $best.immunity_types
            }
        })
    }
}

$sortedPairs = @($pairs | Sort-Object `
    @{ Expression = { $_.metrics.shared_weakness_count }; Descending = $false },
    @{ Expression = { $_.score }; Descending = $true },
    @{ Expression = { $_.metrics.covered_weakness_count }; Descending = $true },
    @{ Expression = { $_.metrics.shared_severe_weakness_count }; Descending = $false },
    @{ Expression = { $_.pair_id }; Descending = $false })

for ($index = 0; $index -lt $sortedPairs.Count; $index++) {
    $sortedPairs[$index] | Add-Member -NotePropertyName rank -NotePropertyValue ($index + 1)
}

$scoring = [ordered]@{
    ordering = @("shared_weakness_count ascending", "score descending", "covered_weakness_count descending", "shared_severe_weakness_count ascending")
    defense_value_formula = "multiplier 0 => 3; otherwise -log2(multiplier)"
    defense_value_examples = [ordered]@{ "0" = 3; "0.25" = 2; "0.5" = 1; "1" = 0; "1.5" = -0.584962500721156; "2" = -1; "3" = -1.58496250072116; "4" = -2 }
    per_type_formula = "0.75 * max(defense_value_1, defense_value_2) + 0.25 * min(defense_value_1, defense_value_2) - shared_weakness_penalty"
    shared_weakness_penalty = [ordered]@{ both_2x = 1.5; both_weak_and_either_4x = 2.5 }
    type_weights = "all 1.0"
    profile_policy = "Evaluate actual ability profiles; use type_only only when no ability profile exists; retain the highest-scoring profile combination per Pokemon pair."
}

$allOutput = [ordered]@{
    metadata = [ordered]@{
        schema_version = "1.0"
        source_file = [System.IO.Path]::GetFileName($inputFullPath)
        pokemon_count = $pokemonList.Count
        pair_count = $sortedPairs.Count
        attack_types = $types
        scoring = $scoring
    }
    pairs = $sortedPairs
}
Write-JsonFile $allOutput $AllPairsOutputPath 20

$byPokemon = [ordered]@{}
foreach ($pokemon in $pokemonList) {
    $personal = [System.Collections.Generic.List[object]]::new()
    foreach ($pair in $sortedPairs) {
        if ($pair.pokemon[0].pokemon_id -eq $pokemon.pokemon_id) { $partner = $pair.pokemon[1] }
        elseif ($pair.pokemon[1].pokemon_id -eq $pokemon.pokemon_id) { $partner = $pair.pokemon[0] }
        else { continue }

        $profilesById = [ordered]@{}
        foreach ($selected in $pair.selected_profiles) { $profilesById[$selected.pokemon_id] = $selected }
        $personal.Add([pscustomobject][ordered]@{
            pair_id = $pair.pair_id
            global_rank = $pair.rank
            score = $pair.score
            partner = $partner
            own_profile = $profilesById[$pokemon.pokemon_id]
            partner_profile = $profilesById[$partner.pokemon_id]
            metrics = [ordered]@{
                shared_weakness_count = $pair.metrics.shared_weakness_count
                shared_severe_weakness_count = $pair.metrics.shared_severe_weakness_count
                covered_weakness_count = $pair.metrics.covered_weakness_count
                covered_by_immunity_count = $pair.metrics.covered_by_immunity_count
                safe_switch_type_count = $pair.metrics.safe_switch_type_count
                both_neutral_or_better_count = $pair.metrics.both_neutral_or_better_count
                immunity_type_count = $pair.metrics.immunity_type_count
            }
        })
    }
    for ($index = 0; $index -lt $personal.Count; $index++) {
        $personal[$index] | Add-Member -NotePropertyName rank -NotePropertyValue ($index + 1)
    }
    $byPokemon[$pokemon.pokemon_id] = [ordered]@{
        pokemon = Get-PokemonSummary $pokemon
        pair_count = $personal.Count
        rankings = $personal.ToArray()
    }
}

$byPokemonOutput = [ordered]@{
    metadata = [ordered]@{
        schema_version = "1.0"
        source_file = [System.IO.Path]::GetFileName($inputFullPath)
        pokemon_count = $pokemonList.Count
        rankings_per_pokemon = $pokemonList.Count - 1
        scoring = $scoring
    }
    pokemon_index = $byPokemon
}
Write-JsonFile $byPokemonOutput $ByPokemonOutputPath 20

Write-Host "Ranked $($sortedPairs.Count) pairs across $($pokemonList.Count) Pokemon."
