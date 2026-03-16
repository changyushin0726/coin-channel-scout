$ErrorActionPreference = "Stop"

$projectRoot = Split-Path -Parent $PSScriptRoot
$distRoot = Join-Path $projectRoot "dist"
$packageName = "coin-channel-scout-local-pack"
$packageDir = Join-Path $distRoot $packageName
$zipPath = Join-Path $distRoot ($packageName + ".zip")

if (Test-Path -LiteralPath $packageDir) {
    Remove-Item -LiteralPath $packageDir -Recurse -Force
}

if (Test-Path -LiteralPath $zipPath) {
    Remove-Item -LiteralPath $zipPath -Force
}

New-Item -ItemType Directory -Path $packageDir -Force | Out-Null

$itemsToCopy = @(
    ".gitignore",
    "Invoke-CoinChannelScout.ps1",
    "Run-Scout.ps1",
    "RUN-Windows.bat",
    "config.sample.json",
    "README.md"
)

foreach ($item in $itemsToCopy) {
    Copy-Item -LiteralPath (Join-Path $projectRoot $item) -Destination (Join-Path $packageDir $item) -Force
}

Copy-Item -LiteralPath (Join-Path $projectRoot "package-assets\START-HERE.md") -Destination (Join-Path $packageDir "START-HERE.md") -Force

Compress-Archive -Path (Join-Path $packageDir "*") -DestinationPath $zipPath -Force

Write-Host "패키지 폴더: $packageDir"
Write-Host "설치팩 zip : $zipPath"
