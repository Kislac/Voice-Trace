param(
  [Parameter(Mandatory = $true)]
  [string]$ImagePath
)

$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$image = (Resolve-Path $ImagePath).Path
$localMedia = (Resolve-Path (Join-Path $repoRoot '.pr-summary')).Path
if (-not $image.StartsWith($localMedia + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase) -or
    [IO.Path]::GetExtension($image) -ne '.png') {
  throw 'Only PNG screenshots inside the ignored .pr-summary directory may be uploaded.'
}

try {
  $repositoryOutput = & gh repo view --json nameWithOwner --jq .nameWithOwner 2>$null
  if ($LASTEXITCODE -ne 0) { throw 'GitHub CLI is not authenticated.' }
  $repository = ([string]$repositoryOutput).Trim()
} catch {
  throw 'Sign in with gh auth login before uploading PR screenshots.'
}
if ($repository -notmatch '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$') {
  throw 'Sign in with gh auth login and select the Voice Trace GitHub repository.'
}
$token = [string](& gh auth token 2>$null)
if ($LASTEXITCODE -ne 0 -or -not $token) { throw 'GitHub CLI authentication is required to upload screenshots.' }

$client = [Net.Http.HttpClient]::new()
$client.DefaultRequestHeaders.Authorization = [Net.Http.Headers.AuthenticationHeaderValue]::new('Bearer', $token)
$client.DefaultRequestHeaders.UserAgent.ParseAdd('Voice-Trace-PR-Summary')
$client.DefaultRequestHeaders.Accept.ParseAdd('application/vnd.github+json')

function Invoke-GitHubApi([string]$method, [string]$path, [object]$data = $null) {
  $request = [Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::new($method), "https://api.github.com/$path")
  try {
    if ($null -ne $data) {
      $request.Content = [Net.Http.StringContent]::new(($data | ConvertTo-Json -Depth 6 -Compress), [Text.Encoding]::UTF8, 'application/json')
    }
    $response = $client.SendAsync($request).GetAwaiter().GetResult()
    try {
      $text = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
      $result = @{ Status = [int]$response.StatusCode; Data = $null }
      if ($text) { $result.Data = $text | ConvertFrom-Json }
      if ($result.Status -ge 400 -and $result.Status -ne 404 -and $result.Status -ne 409 -and $result.Status -ne 422) {
        throw "GitHub API $method $path returned HTTP $($result.Status)."
      }
      return $result
    } finally {
      $response.Dispose()
    }
  } finally {
    $request.Dispose()
  }
}

try {
  $mediaBranch = 'voice-trace-pr-media'
  $basePath = "repos/$repository"
  $reference = Invoke-GitHubApi GET "$basePath/git/ref/heads/$mediaBranch"
  if ($reference.Status -eq 404) {
    $repo = Invoke-GitHubApi GET $basePath
    $defaultRef = Invoke-GitHubApi GET "$basePath/git/ref/heads/$($repo.Data.default_branch)"
    $created = Invoke-GitHubApi POST "$basePath/git/refs" @{ ref = "refs/heads/$mediaBranch"; sha = $defaultRef.Data.object.sha }
    if ($created.Status -eq 422) {
      $reference = Invoke-GitHubApi GET "$basePath/git/ref/heads/$mediaBranch"
      if ($reference.Status -ne 200) { throw 'Could not create the PR media branch.' }
    } elseif ($created.Status -ne 201) {
      throw 'Could not create the PR media branch.'
    }
  }

  $bytes = [IO.File]::ReadAllBytes($image)
  $sha256 = [Security.Cryptography.SHA256]::Create()
  $sha1 = [Security.Cryptography.SHA1]::Create()
  try {
    $digest = [BitConverter]::ToString($sha256.ComputeHash($bytes)).Replace('-', '').ToLowerInvariant()
    $prefix = [Text.Encoding]::ASCII.GetBytes("blob $($bytes.Length)`0")
    $blob = New-Object byte[] ($prefix.Length + $bytes.Length)
    [Array]::Copy($prefix, 0, $blob, 0, $prefix.Length)
    [Array]::Copy($bytes, 0, $blob, $prefix.Length, $bytes.Length)
    $blobSha = [BitConverter]::ToString($sha1.ComputeHash($blob)).Replace('-', '').ToLowerInvariant()
  } finally {
    $sha256.Dispose()
    $sha1.Dispose()
  }

  $assetPath = "pr-images/$digest.png"
  $endpoint = "$basePath/contents/$assetPath"
  $existing = Invoke-GitHubApi GET "${endpoint}?ref=$mediaBranch"
  if ($existing.Status -eq 404) {
    $created = Invoke-GitHubApi PUT $endpoint @{
      branch = $mediaBranch
      message = "Add PR image $($digest.Substring(0, 12))"
      content = [Convert]::ToBase64String($bytes)
    }
    if ($created.Status -eq 409 -or $created.Status -eq 422) {
      $existing = Invoke-GitHubApi GET "${endpoint}?ref=$mediaBranch"
    } elseif ($created.Status -ne 201 -or $created.Data.content.sha -ne $blobSha) {
      throw 'GitHub did not confirm the PR image content.'
    }
  }
  if ($existing.Status -eq 200 -and $existing.Data.sha -ne $blobSha) {
    throw 'Existing PR image differs from the local screenshot; refusing to overwrite it.'
  }
  if ($existing.Status -ne 200 -and $created.Status -ne 201) {
    throw 'Could not verify the uploaded PR image.'
  }
  "https://github.com/$repository/blob/$mediaBranch/${assetPath}?raw=true"
} finally {
  $client.Dispose()
  $token = $null
}