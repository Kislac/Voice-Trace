param(
  [switch]$Release
)

$ErrorActionPreference = 'Stop'

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
  $env:Path = "$( [Environment]::GetEnvironmentVariable('Path', 'User') );$env:Path"
}

$branch = (git branch --show-current).Trim()
if ([string]::IsNullOrWhiteSpace($branch)) {
  $branch = 'unknown'
}

$commit = (git rev-parse --short HEAD).Trim()
$channel = if ($Release) { 'stable' } else { 'development' }
$build = if ($Release) { 'release' } else { 'local' }

$defines = @(
  "--dart-define=APP_CHANNEL=$channel"
  "--dart-define=APP_BUILD=$build"
  "--dart-define=APP_GIT_BRANCH=$branch"
  "--dart-define=APP_GIT_COMMIT=$commit"
)

Push-Location (Join-Path $PSScriptRoot '..\apps\desktop')
try {
  if ($Release) {
    & flutter build windows @defines
  } else {
    & flutter run -d windows @defines
  }
  $exitCode = $LASTEXITCODE
} finally {
  Pop-Location
}

exit $exitCode
