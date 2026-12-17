param(
  [string]$DshHome = $(if ($env:DSH_HOME) { $env:DSH_HOME } else { Join-Path $env:USERPROFILE '.dsh' }),
  [string]$Profile = 'desktop'
)

$ErrorActionPreference = 'Stop'
$pkgRoot = $PSScriptRoot
$profileDir = Join-Path $DshHome "profiles\$Profile"
$scopeDir = Join-Path $profileDir 'node_modules\@yyqrc'
$linkPath = Join-Path $scopeDir 'dsh-agent-plugins'

if (-not (Test-Path (Join-Path $pkgRoot 'lib\index.js'))) {
  throw "Missing lib/index.js under $pkgRoot. Run 'npm run build' first."
}
if (-not (Test-Path $profileDir)) {
  throw "DSH profile directory not found: $profileDir"
}

New-Item -ItemType Directory -Path $scopeDir -Force | Out-Null
if (Test-Path $linkPath) {
  $item = Get-Item $linkPath -Force
  if ($item.LinkType) {
    $item.Delete()
  } else {
    Remove-Item $linkPath -Recurse -Force
  }
}
New-Item -ItemType Junction -Path $linkPath -Target $pkgRoot | Out-Null
Write-Host "Linked $linkPath -> $pkgRoot"

# Clean up dangling legacy @deepseek-ai/dsh-agent-plugins junction.
$legacyLink = Join-Path $DshHome 'profiles\node_modules\@deepseek-ai\dsh-agent-plugins'
if (Test-Path $legacyLink) {
  $legacyItem = Get-Item $legacyLink -Force
  if ($legacyItem.LinkType -and -not (Test-Path (Join-Path $legacyLink 'package.json'))) {
    $legacyItem.Delete()
    Write-Host "Removed dangling legacy junction: $legacyLink"
  }
}
