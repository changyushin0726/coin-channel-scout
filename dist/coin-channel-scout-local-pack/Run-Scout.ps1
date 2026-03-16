[CmdletBinding()]
param(
    [string]$ConfigPath = "",
    [string]$OutputDirectory = "",
    [string[]]$Keyword,
    [switch]$SkipYouTube,
    [switch]$SkipTelegram,
    [switch]$SkipNaverBlog
)

$ErrorActionPreference = "Stop"
$scriptDir = Split-Path -Parent $PSCommandPath
$mainScript = Join-Path $scriptDir "Invoke-CoinChannelScout.ps1"
$defaultConfigPath = Join-Path $scriptDir "config.json"
$sampleConfigPath = Join-Path $scriptDir "config.sample.json"

if (-not (Test-Path -LiteralPath $mainScript)) {
    throw "Invoke-CoinChannelScout.ps1 파일을 찾지 못했습니다."
}

if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    if (-not (Test-Path -LiteralPath $defaultConfigPath) -and (Test-Path -LiteralPath $sampleConfigPath)) {
        Copy-Item -LiteralPath $sampleConfigPath -Destination $defaultConfigPath -Force
        Write-Host "config.json을 config.sample.json 기준으로 자동 생성했습니다."
    }
}

$params = @{}
if (-not [string]::IsNullOrWhiteSpace($ConfigPath)) { $params.ConfigPath = $ConfigPath }
if (-not [string]::IsNullOrWhiteSpace($OutputDirectory)) { $params.OutputDirectory = $OutputDirectory }
if ($Keyword) { $params.Keyword = $Keyword }
if ($SkipYouTube) { $params.SkipYouTube = $true }
if ($SkipTelegram) { $params.SkipTelegram = $true }
if ($SkipNaverBlog) { $params.SkipNaverBlog = $true }

& $mainScript @params
exit $LASTEXITCODE
