param(
  [Parameter(Mandatory = $true)]
  [ValidatePattern('^[a-z0-9]+(?:-[a-z0-9]+)*$')]
  [string]$Name,
  [string]$RepositoryRoot
)

$ErrorActionPreference = 'Stop'
if (-not $RepositoryRoot) { $RepositoryRoot = Join-Path $PSScriptRoot '..' }

Push-Location $RepositoryRoot
try {
  $changes = @(git status --porcelain --untracked-files=normal)
  if ($LASTEXITCODE -ne 0) { throw 'Could not check the working tree.' }
  if ($changes.Count -gt 0) { throw 'Commit or stash all changes before creating a branch.' }

  git fetch origin
  if ($LASTEXITCODE -ne 0) { throw 'Fetch failed; no branch was created.' }

  git rev-parse --verify refs/remotes/origin/main | Out-Null
  if ($LASTEXITCODE -ne 0) { throw 'origin/main does not exist.' }

  $refs = @(git for-each-ref --format='%(refname:short)' refs/heads refs/remotes/origin)
  if ($LASTEXITCODE -ne 0) { throw 'Could not list branches.' }
  $maxVersion = 0
  foreach ($ref in $refs) {
    if ($ref -match '^(?:origin/)?feature/V([0-9]+)-[a-z0-9-]+$') {
      $maxVersion = [Math]::Max($maxVersion, [int]$Matches[1])
    }
  }
  if ($maxVersion -ge 999) { throw 'The Vxxx branch numbers are exhausted.' }

  $version = '{0:D3}' -f ($maxVersion + 1)
  $branch = "feature/V$version-$Name"
  git switch --no-track -c $branch origin/main
  if ($LASTEXITCODE -ne 0) { throw "Could not create $branch." }
  Write-Host "Created $branch from origin/main."
} finally {
  Pop-Location
}