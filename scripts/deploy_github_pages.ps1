param(
    [string]$Repository = "PokemonChampionsTeamBuilder",
    [ValidateSet("public", "private")]
    [string]$Visibility = "public",
    [string]$CommitMessage = "Build Pokemon pair ranking site"
)

$ErrorActionPreference = "Stop"
$root = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot ".."))
Set-Location $root

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
    throw "GitHub CLI (gh) is required: https://cli.github.com/"
}

gh auth status | Out-Host
if ($LASTEXITCODE -ne 0) {
    throw "GitHub authentication is not ready. Run: gh auth login -h github.com -w"
}

if (-not (Test-Path ".git")) { git init }

$gitUserName = git config --get user.name
$gitUserEmail = git config --get user.email
if ([string]::IsNullOrWhiteSpace($gitUserName) -or [string]::IsNullOrWhiteSpace($gitUserEmail)) {
    $githubLogin = gh api user --jq .login
    $githubId = gh api user --jq .id
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($githubLogin) -or [string]::IsNullOrWhiteSpace($githubId)) {
        throw "Could not read the authenticated GitHub account for Git commit identity."
    }
    if ([string]::IsNullOrWhiteSpace($gitUserName)) { git config user.name $githubLogin }
    if ([string]::IsNullOrWhiteSpace($gitUserEmail)) { git config user.email "$githubId+$githubLogin@users.noreply.github.com" }
    Write-Host "Configured repository-local Git identity for $githubLogin."
}

git add --all
git diff --cached --quiet
if ($LASTEXITCODE -ne 0) {
    git commit -m $CommitMessage
    if ($LASTEXITCODE -ne 0) { throw "Git commit failed." }
}

$hasOrigin = @((git remote)) -contains "origin"
if (-not $hasOrigin) {
    $visibilityFlag = "--$Visibility"
    gh repo create $Repository $visibilityFlag --source . --remote origin --push
    if ($LASTEXITCODE -ne 0) { throw "GitHub repository creation or initial push failed." }
} else {
    $branch = git branch --show-current
    git push --set-upstream origin $branch
    if ($LASTEXITCODE -ne 0) { throw "Git push failed." }
}

$repositoryWithOwner = gh repo view --json nameWithOwner --jq .nameWithOwner
$previousErrorPreference = $ErrorActionPreference
$ErrorActionPreference = "Continue"
gh api "repos/$repositoryWithOwner/pages" --silent 2>$null
$pagesExists = $LASTEXITCODE -eq 0
$ErrorActionPreference = $previousErrorPreference
if ($pagesExists) {
    gh api --method PUT "repos/$repositoryWithOwner/pages" -f build_type=workflow | Out-Null
} else {
    gh api --method POST "repos/$repositoryWithOwner/pages" -f build_type=workflow | Out-Null
}
if ($LASTEXITCODE -ne 0) { throw "Could not enable GitHub Pages with the workflow publishing source." }

Write-Host "Deployment workflow pushed for $repositoryWithOwner."
Write-Host "Check progress: gh run watch"
Write-Host "Pages URL: https://$($repositoryWithOwner.Split('/')[0]).github.io/$($repositoryWithOwner.Split('/')[1])/"
