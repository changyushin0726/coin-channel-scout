[CmdletBinding()]
param(
    [string]$ConfigPath = "",
    [string[]]$Keyword,
    [string]$OutputDirectory = "",
    [switch]$SkipYouTube,
    [switch]$SkipTelegram,
    [switch]$SkipNaverBlog
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
$script:RegexOptions = [System.Text.RegularExpressions.RegexOptions]::IgnoreCase -bor [System.Text.RegularExpressions.RegexOptions]::Singleline

if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    $ConfigPath = Join-Path (Split-Path -Parent $PSCommandPath) "config.json"
}

if ([string]::IsNullOrWhiteSpace($OutputDirectory)) {
    $OutputDirectory = Join-Path (Split-Path -Parent $PSCommandPath) "output"
}

function ConvertTo-Hashtable {
    param([Parameter(ValueFromPipeline = $true)]$InputObject)

    if ($null -eq $InputObject) {
        return $null
    }

    if ($InputObject -is [System.Collections.IDictionary]) {
        $table = @{}
        foreach ($key in $InputObject.Keys) {
            $table[$key] = ConvertTo-Hashtable $InputObject[$key]
        }
        return $table
    }

    if ($InputObject -is [pscustomobject]) {
        $table = @{}
        foreach ($property in $InputObject.PSObject.Properties) {
            $table[$property.Name] = ConvertTo-Hashtable $property.Value
        }
        return $table
    }

    if (($InputObject -is [System.Collections.IEnumerable]) -and -not ($InputObject -is [string])) {
        $items = @()
        foreach ($item in $InputObject) {
            $items += ,(ConvertTo-Hashtable $item)
        }
        return $items
    }

    return $InputObject
}

function Merge-Hashtable {
    param(
        [hashtable]$Base,
        [hashtable]$Override
    )

    foreach ($key in $Override.Keys) {
        $overrideValue = $Override[$key]
        if ($Base.ContainsKey($key) -and $Base[$key] -is [hashtable] -and $overrideValue -is [hashtable]) {
            Merge-Hashtable -Base $Base[$key] -Override $overrideValue
            continue
        }

        $Base[$key] = $overrideValue
    }
}

function Get-DefaultConfig {
    return @{
        keywords = @("코인 선물")
        http = @{
            userAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/132.0.0.0 Safari/537.36"
            delayMs = 700
            timeoutSec = 45
        }
        youtube = @{
            enabled = $true
            apiKey = ""
            maxPages = 3
            maxResultsPerPage = 50
            regionCode = "KR"
            fallbackToBing = $true
        }
        telegram = @{
            enabled = $true
            maxSearchPages = 3
            verifyCandidates = $true
        }
        naverBlog = @{
            enabled = $true
            clientId = ""
            clientSecret = ""
            maxPages = 5
            display = 100
            sort = "sim"
            fallbackToWebSearch = $true
        }
    }
}

function Initialize-Config {
    param(
        [string]$ConfigPath,
        [string[]]$Keyword
    )

    $config = Get-DefaultConfig

    if (Test-Path -LiteralPath $ConfigPath) {
        $userConfig = Get-Content -LiteralPath $ConfigPath -Raw | ConvertFrom-Json
        Merge-Hashtable -Base $config -Override (ConvertTo-Hashtable $userConfig)
    }

    if ($Keyword -and (@($Keyword).Length -gt 0)) {
        $config.keywords = @($Keyword | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique)
    }

    if ($env:COIN_SCOUT_KEYWORDS) {
        $config.keywords = @($env:COIN_SCOUT_KEYWORDS.Split(",") | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Select-Object -Unique)
    }

    if ($env:YOUTUBE_API_KEY) {
        $config.youtube.apiKey = $env:YOUTUBE_API_KEY.Trim()
    }

    if ($env:NAVER_CLIENT_ID) {
        $config.naverBlog.clientId = $env:NAVER_CLIENT_ID.Trim()
    }

    if ($env:NAVER_CLIENT_SECRET) {
        $config.naverBlog.clientSecret = $env:NAVER_CLIENT_SECRET.Trim()
    }

    if ($SkipYouTube) {
        $config.youtube.enabled = $false
    }

    if ($SkipTelegram) {
        $config.telegram.enabled = $false
    }

    if ($SkipNaverBlog) {
        $config.naverBlog.enabled = $false
    }

    $config.keywords = @(As-Array $config.keywords | ForEach-Object { [string]$_ } | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Select-Object -Unique)
    if ($config.keywords.Length -eq 0) {
        throw "최소 1개 이상의 키워드가 필요합니다."
    }

    return $config
}

function ConvertTo-QueryString {
    param([hashtable]$Parameters)

    $pairs = @()
    foreach ($entry in $Parameters.GetEnumerator()) {
        if ($null -eq $entry.Value -or [string]::IsNullOrWhiteSpace([string]$entry.Value)) {
            continue
        }

        $pairs += ("{0}={1}" -f [System.Uri]::EscapeDataString([string]$entry.Key), [System.Uri]::EscapeDataString([string]$entry.Value))
    }

    return ($pairs -join "&")
}

function Start-RequestDelay {
    param([hashtable]$Config)

    $delayMs = [int]$Config.http.delayMs
    if ($delayMs -gt 0) {
        Start-Sleep -Milliseconds $delayMs
    }
}

function Get-DefaultHeaders {
    param([hashtable]$Config)

    return @{
        "User-Agent" = [string]$Config.http.userAgent
        "Accept-Language" = "ko-KR,ko;q=0.9,en-US;q=0.7,en;q=0.6"
        "Cache-Control" = "no-cache"
    }
}

function Invoke-JsonRequest {
    param(
        [string]$Uri,
        [hashtable]$Config,
        [hashtable]$Headers
    )

    $requestHeaders = Get-DefaultHeaders -Config $Config
    if ($Headers) {
        foreach ($key in $Headers.Keys) {
            $requestHeaders[$key] = $Headers[$key]
        }
    }

    Start-RequestDelay -Config $Config
    return Invoke-RestMethod -Method Get -Uri $Uri -Headers $requestHeaders -TimeoutSec ([int]$Config.http.timeoutSec)
}

function Invoke-PageRequest {
    param(
        [string]$Uri,
        [hashtable]$Config,
        [hashtable]$Headers
    )

    $requestHeaders = Get-DefaultHeaders -Config $Config
    if ($Headers) {
        foreach ($key in $Headers.Keys) {
            $requestHeaders[$key] = $Headers[$key]
        }
    }

    $requestParams = @{
        Method = "Get"
        Uri = $Uri
        Headers = $requestHeaders
        TimeoutSec = ([int]$Config.http.timeoutSec)
    }

    if ($PSVersionTable.PSEdition -eq "Desktop") {
        $requestParams.UseBasicParsing = $true
    }

    Start-RequestDelay -Config $Config
    return Invoke-WebRequest @requestParams
}

function Decode-Text {
    param([AllowNull()][string]$Value)

    if ($null -eq $Value) {
        return ""
    }

    return [System.Net.WebUtility]::HtmlDecode($Value)
}

function Remove-Html {
    param([AllowNull()][string]$Value)

    if ([string]::IsNullOrWhiteSpace($Value)) {
        return ""
    }

    return [regex]::Replace($Value, "<[^>]+>", " ")
}

function Normalize-Whitespace {
    param([AllowNull()][string]$Value)

    $decoded = Decode-Text $Value
    $stripped = Remove-Html $decoded
    return ([regex]::Replace($stripped, "\s+", " ")).Trim()
}

function Get-MetaContent {
    param(
        [string]$Html,
        [string]$AttributeName,
        [string]$AttributeValue
    )

    $pattern = '<meta[^>]+{0}\s*=\s*["'']{1}["''][^>]+content\s*=\s*["''](?<content>[^"'']*)["'']' -f [regex]::Escape($AttributeName), [regex]::Escape($AttributeValue)
    $match = [regex]::Match($Html, $pattern, $script:RegexOptions)
    if ($match.Success) {
        return Normalize-Whitespace $match.Groups["content"].Value
    }

    $pattern = '<meta[^>]+content\s*=\s*["''](?<content>[^"'']*)["''][^>]+{0}\s*=\s*["'']{1}["'']' -f [regex]::Escape($AttributeName), [regex]::Escape($AttributeValue)
    $match = [regex]::Match($Html, $pattern, $script:RegexOptions)
    if ($match.Success) {
        return Normalize-Whitespace $match.Groups["content"].Value
    }

    return ""
}

function Get-CanonicalHref {
    param([string]$Html)

    $match = [regex]::Match($Html, '<link[^>]+rel\s*=\s*["'']canonical["''][^>]+href\s*=\s*["''](?<href>[^"'']+)["'']', $script:RegexOptions)
    if ($match.Success) {
        return (Decode-Text $match.Groups["href"].Value).Trim()
    }

    $match = [regex]::Match($Html, '<link[^>]+href\s*=\s*["''](?<href>[^"'']+)["''][^>]+rel\s*=\s*["'']canonical["'']', $script:RegexOptions)
    if ($match.Success) {
        return (Decode-Text $match.Groups["href"].Value).Trim()
    }

    return ""
}

function Get-TitleTag {
    param([string]$Html)

    $match = [regex]::Match($Html, '<title[^>]*>(?<title>.*?)</title>', $script:RegexOptions)
    if ($match.Success) {
        return Normalize-Whitespace $match.Groups["title"].Value
    }

    return ""
}

function Get-PageMetadata {
    param(
        [string]$Url,
        [hashtable]$Config
    )

    try {
        $response = Invoke-PageRequest -Uri $Url -Config $Config
    }
    catch {
        return $null
    }

    $html = [string]$response.Content
    if ([string]::IsNullOrWhiteSpace($html)) {
        return $null
    }

    $sampleLength = [Math]::Min($html.Length, 60000)
    $sample = Normalize-Whitespace ($html.Substring(0, $sampleLength))

    return [pscustomobject]@{
        Url = $Url
        Canonical = Get-CanonicalHref -Html $html
        Title = (Get-MetaContent -Html $html -AttributeName "property" -AttributeValue "og:title")
        Description = (Get-MetaContent -Html $html -AttributeName "property" -AttributeValue "og:description")
        SearchText = $sample
        HtmlTitle = Get-TitleTag -Html $html
    }
}

function Get-PreferredText {
    param([string[]]$Candidates)

    foreach ($candidate in $Candidates) {
        if (-not [string]::IsNullOrWhiteSpace($candidate)) {
            return $candidate.Trim()
        }
    }

    return ""
}

function As-Array {
    param($Value)

    if ($null -eq $Value) {
        return ,@()
    }

    return ,@($Value)
}

function Test-KeywordHit {
    param(
        [string]$Keyword,
        [string[]]$Texts
    )

    $needle = Normalize-Whitespace $Keyword
    if ([string]::IsNullOrWhiteSpace($needle)) {
        return $false
    }

    $needle = $needle.ToLowerInvariant()
    foreach ($text in $Texts) {
        if ([string]::IsNullOrWhiteSpace($text)) {
            continue
        }

        $haystack = (Normalize-Whitespace $text).ToLowerInvariant()
        if ($haystack.Contains($needle)) {
            return $true
        }
    }

    return $false
}

function New-DiscoveryRecord {
    param(
        [string]$Platform,
        [string]$EntityType,
        [string]$Name,
        [string]$Handle,
        [string]$Url,
        [string]$Description,
        [object[]]$MatchedKeywords,
        [object[]]$Evidence,
        [string]$SourceMethod,
        [double]$Confidence,
        [AllowNull()]$FollowerCount,
        [hashtable]$Metadata
    )

    return [pscustomobject]@{
        Platform = $Platform
        EntityType = $EntityType
        Name = $Name
        Handle = $Handle
        Url = $Url
        Description = $Description
        MatchedKeywords = @($MatchedKeywords | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) } | Select-Object -Unique)
        Evidence = @($Evidence | Where-Object { $null -ne $_ })
        SourceMethod = $SourceMethod
        Confidence = [Math]::Round($Confidence, 2)
        FollowerCount = $FollowerCount
        Metadata = if ($Metadata) { $Metadata } else { @{} }
        RetrievedAt = (Get-Date).ToString("o")
    }
}

function Merge-DiscoveryRecords {
    param([object[]]$Records)

    $merged = @{}
    foreach ($record in $Records) {
        if ($null -eq $record -or [string]::IsNullOrWhiteSpace($record.Url)) {
            continue
        }

        $key = ("{0}|{1}" -f $record.Platform.ToLowerInvariant(), $record.Url.ToLowerInvariant())
        if (-not $merged.ContainsKey($key)) {
            $merged[$key] = New-DiscoveryRecord -Platform $record.Platform -EntityType $record.EntityType -Name $record.Name -Handle $record.Handle -Url $record.Url -Description $record.Description -MatchedKeywords $record.MatchedKeywords -Evidence $record.Evidence -SourceMethod $record.SourceMethod -Confidence ([double]$record.Confidence) -FollowerCount $record.FollowerCount -Metadata (ConvertTo-Hashtable $record.Metadata)
            continue
        }

        $target = $merged[$key]
        $target.MatchedKeywords = @($target.MatchedKeywords + $record.MatchedKeywords | Where-Object { $_ } | Select-Object -Unique)
        $target.Evidence = @($target.Evidence + $record.Evidence | Where-Object { $null -ne $_ })

        if ([string]::IsNullOrWhiteSpace($target.Name) -and -not [string]::IsNullOrWhiteSpace($record.Name)) {
            $target.Name = $record.Name
        }

        if ([string]::IsNullOrWhiteSpace($target.Handle) -and -not [string]::IsNullOrWhiteSpace($record.Handle)) {
            $target.Handle = $record.Handle
        }

        if ([string]::IsNullOrWhiteSpace($target.Description) -and -not [string]::IsNullOrWhiteSpace($record.Description)) {
            $target.Description = $record.Description
        }

        if (($null -eq $target.FollowerCount -or [string]::IsNullOrWhiteSpace([string]$target.FollowerCount)) -and $null -ne $record.FollowerCount) {
            $target.FollowerCount = $record.FollowerCount
        }

        if ([double]$record.Confidence -gt [double]$target.Confidence) {
            $target.Confidence = [double]$record.Confidence
        }

        if ($record.Metadata) {
            foreach ($entry in (ConvertTo-Hashtable $record.Metadata).GetEnumerator()) {
                if (-not $target.Metadata.ContainsKey($entry.Key) -or [string]::IsNullOrWhiteSpace([string]$target.Metadata[$entry.Key])) {
                    $target.Metadata[$entry.Key] = $entry.Value
                }
            }
        }
    }

    return @($merged.Values)
}

function Search-Bing {
    param(
        [string[]]$Queries,
        [int]$MaxPages,
        [hashtable]$Config
    )

    $results = @()
    foreach ($query in ($Queries | Where-Object { $_ } | Select-Object -Unique)) {
        for ($pageIndex = 0; $pageIndex -lt $MaxPages; $pageIndex++) {
            $uri = "https://www.bing.com/search?{0}" -f (ConvertTo-QueryString @{ q = $query; first = (1 + ($pageIndex * 10)); count = 10; setlang = "ko" })

            try {
                $response = Invoke-PageRequest -Uri $uri -Config $Config
            }
            catch {
                break
            }

            $html = [string]$response.Content
            $matches = [regex]::Matches($html, '<li class="b_algo".*?</li>', $script:RegexOptions)
            if ($matches.Count -eq 0) {
                break
            }

            foreach ($match in $matches) {
                $block = $match.Value
                $urlMatch = [regex]::Match($block, '<a[^>]+href="(?<url>https?://[^"]+)"', $script:RegexOptions)
                if (-not $urlMatch.Success) {
                    continue
                }

                $titleMatch = [regex]::Match($block, '<h2[^>]*>.*?<a[^>]*>(?<title>.*?)</a>', $script:RegexOptions)
                $snippetMatch = [regex]::Match($block, '<p>(?<snippet>.*?)</p>', $script:RegexOptions)
                $results += [pscustomobject]@{
                    Engine = "bing"
                    Query = $query
                    Page = ($pageIndex + 1)
                    Url = (Decode-Text $urlMatch.Groups["url"].Value).Trim()
                    Title = Normalize-Whitespace $titleMatch.Groups["title"].Value
                    Snippet = Normalize-Whitespace $snippetMatch.Groups["snippet"].Value
                }
            }
        }
    }

    return $results
}
function Normalize-YouTubeChannelUrl {
    param([string]$Url)

    if ([string]::IsNullOrWhiteSpace($Url)) {
        return ""
    }

    $clean = (Decode-Text $Url).Trim()
    if ($clean -match 'https?://(?:www\.)?youtube\.com/(?<path>@[^/?#]+|channel/[^/?#]+|c/[^/?#]+|user/[^/?#]+)') {
        return ("https://www.youtube.com/{0}" -f $matches["path"])
    }

    return ""
}

function Get-YouTubeHandle {
    param([string]$Url)

    if ($Url -match '/(?<handle>@[^/?#]+)$') {
        return $matches["handle"]
    }

    return ""
}

function Get-YouTubeChannelDetails {
    param(
        [string[]]$ChannelIds,
        [hashtable]$Config
    )

    $details = @{}
    if (-not $ChannelIds -or $ChannelIds.Count -eq 0) {
        return $details
    }

    $apiKey = [string]$Config.youtube.apiKey
    $uniqueIds = @($ChannelIds | Where-Object { $_ } | Select-Object -Unique)
    for ($index = 0; $index -lt $uniqueIds.Count; $index += 50) {
        $batch = $uniqueIds[$index..([Math]::Min($index + 49, $uniqueIds.Count - 1))]
        $uri = "https://www.googleapis.com/youtube/v3/channels?{0}" -f (ConvertTo-QueryString @{ part = "snippet,statistics"; id = ($batch -join ","); key = $apiKey })

        try {
            $response = Invoke-JsonRequest -Uri $uri -Config $Config
        }
        catch {
            continue
        }

        foreach ($item in $response.items) {
            $details[$item.id] = $item
        }
    }

    return $details
}

function Get-YouTubeChannelsFromApi {
    param(
        [string]$Keyword,
        [hashtable]$Config
    )

    $apiKey = [string]$Config.youtube.apiKey
    if ([string]::IsNullOrWhiteSpace($apiKey)) {
        return ,@()
    }

    $records = @()
    $pageToken = ""
    $pageCount = 0
    do {
        $params = @{ part = "snippet"; q = $Keyword; type = "channel"; maxResults = ([Math]::Min([int]$Config.youtube.maxResultsPerPage, 50)); key = $apiKey; regionCode = [string]$Config.youtube.regionCode }
        if (-not [string]::IsNullOrWhiteSpace($pageToken)) {
            $params.pageToken = $pageToken
        }

        $uri = "https://www.googleapis.com/youtube/v3/search?{0}" -f (ConvertTo-QueryString $params)
        try {
            $response = Invoke-JsonRequest -Uri $uri -Config $Config
        }
        catch {
            break
        }

        $channelIds = @($response.items | ForEach-Object { $_.id.channelId } | Where-Object { $_ } | Select-Object -Unique)
        $details = Get-YouTubeChannelDetails -ChannelIds $channelIds -Config $Config

        foreach ($item in $response.items) {
            if (-not $item.id.channelId) {
                continue
            }

            $detail = $details[$item.id.channelId]
            $url = "https://www.youtube.com/channel/{0}" -f $item.id.channelId
            $handle = ""
            $description = Normalize-Whitespace $item.snippet.description
            $name = Normalize-Whitespace $item.snippet.channelTitle
            $metadata = @{ channelId = $item.id.channelId; publishedAt = [string]$item.snippet.publishedAt }
            $followers = $null

            if ($detail) {
                $name = Get-PreferredText @((Normalize-Whitespace $detail.snippet.title), $name)
                $description = Get-PreferredText @((Normalize-Whitespace $detail.snippet.description), $description)
                $handle = Normalize-Whitespace $detail.snippet.customUrl
                $followers = $detail.statistics.subscriberCount
                $metadata["viewCount"] = $detail.statistics.viewCount
                $metadata["videoCount"] = $detail.statistics.videoCount
            }

            $evidence = [pscustomobject]@{ Keyword = $Keyword; EvidenceType = "youtube-channel-search"; Title = $name; Snippet = $description; SourceUrl = $url }
            $records += New-DiscoveryRecord -Platform "youtube" -EntityType "channel" -Name $name -Handle $handle -Url $url -Description $description -MatchedKeywords @($Keyword) -Evidence @($evidence) -SourceMethod "youtube-api" -Confidence 0.95 -FollowerCount $followers -Metadata $metadata
        }

        $pageCount += 1
        if ($pageCount -ge [int]$Config.youtube.maxPages) {
            $pageToken = ""
        }
        else {
            $pageToken = [string]$response.nextPageToken
        }
    } while (-not [string]::IsNullOrWhiteSpace($pageToken))

    return $records
}

function Get-YouTubeChannelsFromWeb {
    param(
        [string]$Keyword,
        [hashtable]$Config
    )

    $queries = @(
        ('site:youtube.com/@ "{0}"' -f $Keyword),
        ('site:youtube.com/channel "{0}"' -f $Keyword),
        ('site:youtube.com/c "{0}"' -f $Keyword),
        ('site:youtube.com/user "{0}"' -f $Keyword)
    )

    $searchResults = Search-Bing -Queries $queries -MaxPages ([int]$Config.youtube.maxPages) -Config $Config
    $records = @()

    foreach ($result in $searchResults) {
        $channelUrl = Normalize-YouTubeChannelUrl -Url $result.Url
        if ([string]::IsNullOrWhiteSpace($channelUrl)) {
            continue
        }

        $metadata = Get-PageMetadata -Url $channelUrl -Config $Config
        $name = Get-PreferredText @($(if ($metadata) { $metadata.Title } else { "" }), $result.Title)
        $description = Get-PreferredText @($(if ($metadata) { $metadata.Description } else { "" }), $result.Snippet)
        $texts = @($name, $description, $result.Title, $result.Snippet, $(if ($metadata) { $metadata.SearchText } else { "" }))
        if (-not (Test-KeywordHit -Keyword $Keyword -Texts $texts)) {
            continue
        }

        $evidence = [pscustomobject]@{ Keyword = $Keyword; EvidenceType = "bing-site-search"; Title = $result.Title; Snippet = $result.Snippet; SourceUrl = $result.Url; Query = $result.Query }
        $records += New-DiscoveryRecord -Platform "youtube" -EntityType "channel" -Name $name -Handle (Get-YouTubeHandle -Url $channelUrl) -Url $channelUrl -Description $description -MatchedKeywords @($Keyword) -Evidence @($evidence) -SourceMethod "bing-site-search" -Confidence 0.72 -FollowerCount $null -Metadata @{ canonical = $(if ($metadata) { $metadata.Canonical } else { "" }) }
    }

    return Merge-DiscoveryRecords -Records $records
}

function Get-YouTubeChannels {
    param(
        [string]$Keyword,
        [hashtable]$Config
    )

    $records = @()
    $records += Get-YouTubeChannelsFromApi -Keyword $Keyword -Config $Config
    if (($records.Count -eq 0) -and [bool]$Config.youtube.fallbackToBing) {
        $records += Get-YouTubeChannelsFromWeb -Keyword $Keyword -Config $Config
    }

    return Merge-DiscoveryRecords -Records $records
}
function Normalize-NaverBlogUrl {
    param(
        [string]$PrimaryUrl,
        [string]$FallbackUrl
    )

    foreach ($candidate in @($PrimaryUrl, $FallbackUrl)) {
        if ([string]::IsNullOrWhiteSpace($candidate)) {
            continue
        }

        $clean = (Decode-Text $candidate).Trim()
        if ($clean -match 'https?://(?:m\.)?blog\.naver\.com/(?<blogId>[^/?#&]+)') {
            return ("https://blog.naver.com/{0}" -f $matches["blogId"])
        }

        if ($clean -match 'blogId=(?<blogId>[^&#]+)') {
            return ("https://blog.naver.com/{0}" -f $matches["blogId"])
        }
    }

    return ""
}

function Get-NaverBlogsFromApi {
    param(
        [string]$Keyword,
        [hashtable]$Config
    )

    $clientId = [string]$Config.naverBlog.clientId
    $clientSecret = [string]$Config.naverBlog.clientSecret
    if ([string]::IsNullOrWhiteSpace($clientId) -or [string]::IsNullOrWhiteSpace($clientSecret)) {
        return ,@()
    }

    $records = @{}
    $display = [Math]::Min([int]$Config.naverBlog.display, 100)
    $maxPages = [int]$Config.naverBlog.maxPages

    for ($pageIndex = 0; $pageIndex -lt $maxPages; $pageIndex++) {
        $start = 1 + ($pageIndex * $display)
        if ($start -gt 1000) {
            break
        }

        $uri = "https://openapi.naver.com/v1/search/blog.json?{0}" -f (ConvertTo-QueryString @{ query = $Keyword; display = $display; start = $start; sort = [string]$Config.naverBlog.sort })
        try {
            $response = Invoke-JsonRequest -Uri $uri -Config $Config -Headers @{ "X-Naver-Client-Id" = $clientId; "X-Naver-Client-Secret" = $clientSecret }
        }
        catch {
            break
        }

        foreach ($item in $response.items) {
            $blogUrl = Normalize-NaverBlogUrl -PrimaryUrl ([string]$item.bloggerlink) -FallbackUrl ([string]$item.link)
            if ([string]::IsNullOrWhiteSpace($blogUrl)) {
                continue
            }

            if (-not $records.ContainsKey($blogUrl)) {
                $records[$blogUrl] = New-DiscoveryRecord -Platform "naver_blog" -EntityType "blog" -Name (Normalize-Whitespace $item.bloggername) -Handle "" -Url $blogUrl -Description "" -MatchedKeywords @($Keyword) -Evidence @() -SourceMethod "naver-blog-api" -Confidence 0.9 -FollowerCount $null -Metadata @{}
            }

            $record = $records[$blogUrl]
            $record.MatchedKeywords = @($record.MatchedKeywords + $Keyword | Select-Object -Unique)
            $record.Evidence += [pscustomobject]@{ Keyword = $Keyword; EvidenceType = "naver-blog-post"; Title = Normalize-Whitespace $item.title; Snippet = Normalize-Whitespace $item.description; SourceUrl = (Decode-Text $item.link); PostDate = [string]$item.postdate }
            if ([string]::IsNullOrWhiteSpace($record.Description)) {
                $record.Description = Normalize-Whitespace $item.description
            }
        }
    }

    return @($records.Values)
}

function Get-NaverBlogCandidatesFromSearchHtml {
    param([string]$Html)

    $urls = @()
    $matches = [regex]::Matches($Html, 'https?://(?:m\.)?blog\.naver\.com/[^"''<>\s]+', $script:RegexOptions)
    foreach ($match in $matches) {
        $urls += (Decode-Text $match.Value).Trim()
    }

    return @($urls | Select-Object -Unique)
}

function Get-NaverBlogsFromWeb {
    param(
        [string]$Keyword,
        [hashtable]$Config
    )

    $records = @{}
    for ($pageIndex = 0; $pageIndex -lt [int]$Config.naverBlog.maxPages; $pageIndex++) {
        $start = 1 + ($pageIndex * 10)
        $uri = "https://search.naver.com/search.naver?{0}" -f (ConvertTo-QueryString @{ where = "blog"; query = $Keyword; start = $start })

        try {
            $response = Invoke-PageRequest -Uri $uri -Config $Config
        }
        catch {
            break
        }

        $candidateUrls = Get-NaverBlogCandidatesFromSearchHtml -Html ([string]$response.Content)
        foreach ($candidateUrl in $candidateUrls) {
            $blogUrl = Normalize-NaverBlogUrl -PrimaryUrl $candidateUrl -FallbackUrl $candidateUrl
            if ([string]::IsNullOrWhiteSpace($blogUrl)) {
                continue
            }

            if (-not $records.ContainsKey($blogUrl)) {
                $metadata = Get-PageMetadata -Url $blogUrl -Config $Config
                $name = Get-PreferredText @($(if ($metadata) { $metadata.Title } else { "" }), $blogUrl)
                $description = Get-PreferredText @($(if ($metadata) { $metadata.Description } else { "" }), "")
                $records[$blogUrl] = New-DiscoveryRecord -Platform "naver_blog" -EntityType "blog" -Name $name -Handle "" -Url $blogUrl -Description $description -MatchedKeywords @($Keyword) -Evidence @([pscustomobject]@{ Keyword = $Keyword; EvidenceType = "naver-blog-search-page"; Title = $name; Snippet = $description; SourceUrl = $candidateUrl }) -SourceMethod "naver-search-page" -Confidence 0.66 -FollowerCount $null -Metadata @{ canonical = $(if ($metadata) { $metadata.Canonical } else { "" }) }
            }
            else {
                $records[$blogUrl].MatchedKeywords = @($records[$blogUrl].MatchedKeywords + $Keyword | Select-Object -Unique)
            }
        }
    }

    return @($records.Values)
}

function Get-NaverBlogs {
    param(
        [string]$Keyword,
        [hashtable]$Config
    )

    $records = @()
    $records += Get-NaverBlogsFromApi -Keyword $Keyword -Config $Config
    if (($records.Count -eq 0) -and [bool]$Config.naverBlog.fallbackToWebSearch) {
        $records += Get-NaverBlogsFromWeb -Keyword $Keyword -Config $Config
    }

    return Merge-DiscoveryRecords -Records $records
}
function Normalize-TelegramUrl {
    param([string]$Url)

    if ([string]::IsNullOrWhiteSpace($Url)) {
        return ""
    }

    $clean = (Decode-Text $Url).Trim()
    if ($clean -notmatch 'https?://(?:t\.me|telegram\.me)/') {
        return ""
    }

    if ($clean -match 'https?://(?:t\.me|telegram\.me)/(?:s/)?(?<slug>[A-Za-z0-9_]{4,})') {
        $slug = $matches["slug"]
        if ($slug -in @("joinchat", "share", "addstickers", "proxy", "iv")) {
            return ""
        }

        return ("https://t.me/{0}" -f $slug)
    }

    return ""
}

function Get-TelegramSlug {
    param([string]$Url)

    if ($Url -match 'https?://(?:t\.me|telegram\.me)/(?<slug>[A-Za-z0-9_]{4,})/?$') {
        return $matches["slug"]
    }

    return ""
}

function Get-TelegramPreviewUrl {
    param([string]$ChannelUrl)

    $slug = Get-TelegramSlug -Url $ChannelUrl
    if ([string]::IsNullOrWhiteSpace($slug)) {
        return ""
    }

    return ("https://t.me/s/{0}" -f $slug)
}

function Get-TelegramChannels {
    param(
        [string]$Keyword,
        [hashtable]$Config
    )

    $queries = @(
        ('site:t.me "{0}"' -f $Keyword),
        ('"{0}" site:t.me' -f $Keyword),
        ('site:telegram.me "{0}"' -f $Keyword)
    )

    $searchResults = Search-Bing -Queries $queries -MaxPages ([int]$Config.telegram.maxSearchPages) -Config $Config
    $records = @()

    foreach ($result in $searchResults) {
        $channelUrl = Normalize-TelegramUrl -Url $result.Url
        if ([string]::IsNullOrWhiteSpace($channelUrl)) {
            continue
        }

        $metadata = $null
        if ([bool]$Config.telegram.verifyCandidates) {
            $previewUrl = Get-TelegramPreviewUrl -ChannelUrl $channelUrl
            if ($previewUrl) {
                $metadata = Get-PageMetadata -Url $previewUrl -Config $Config
            }
        }

        $name = Get-PreferredText @($(if ($metadata) { $metadata.Title } else { "" }), $result.Title)
        $description = Get-PreferredText @($(if ($metadata) { $metadata.Description } else { "" }), $result.Snippet)
        $texts = @($name, $description, $result.Title, $result.Snippet, $(if ($metadata) { $metadata.SearchText } else { "" }))
        if (-not (Test-KeywordHit -Keyword $Keyword -Texts $texts)) {
            continue
        }

        $evidence = [pscustomobject]@{ Keyword = $Keyword; EvidenceType = "telegram-public-index"; Title = $result.Title; Snippet = $result.Snippet; SourceUrl = $result.Url; Query = $result.Query }
        $confidence = if ($metadata) { 0.74 } else { 0.62 }
        $records += New-DiscoveryRecord -Platform "telegram" -EntityType "channel" -Name $name -Handle (Get-TelegramSlug -Url $channelUrl) -Url $channelUrl -Description $description -MatchedKeywords @($Keyword) -Evidence @($evidence) -SourceMethod "bing-site-search+telegram-preview" -Confidence $confidence -FollowerCount $null -Metadata @{ previewUrl = $(if ($metadata) { $metadata.Url } else { "" }); canonical = $(if ($metadata) { $metadata.Canonical } else { "" }) }
    }

    return Merge-DiscoveryRecords -Records $records
}

function ConvertTo-CsvRow {
    param([object]$Record)

    $evidencePreview = @($Record.Evidence | Select-Object -First 3 | ForEach-Object {
            Get-PreferredText @($_.Title, $_.Snippet, $_.SourceUrl)
        }) -join " || "

    return [pscustomobject]@{
        platform = $Record.Platform
        entity_type = $Record.EntityType
        name = $Record.Name
        handle = $Record.Handle
        url = $Record.Url
        description = $Record.Description
        matched_keywords = ($Record.MatchedKeywords -join " | ")
        evidence_count = @($Record.Evidence).Count
        evidence_preview = $evidencePreview
        source_method = $Record.SourceMethod
        confidence = $Record.Confidence
        follower_count = $Record.FollowerCount
        retrieved_at = $Record.RetrievedAt
    }
}

function New-SummaryMarkdown {
    param(
        [object[]]$Records,
        [string[]]$Keywords
    )

    $Records = As-Array $Records
    $lines = @()
    $lines += "# Coin Futures Discovery Summary"
    $lines += ""
    $lines += ("- GeneratedAt: {0}" -f (Get-Date).ToString("yyyy-MM-dd HH:mm:ss zzz"))
    $lines += ("- Keywords: {0}" -f ($Keywords -join ", "))
    $lines += ("- TotalRecords: {0}" -f $Records.Count)
    $lines += ""
    $lines += "## Platform Counts"
    foreach ($group in ($Records | Group-Object Platform | Sort-Object Name)) {
        $lines += ("- {0}: {1}" -f $group.Name, $group.Count)
    }

    $lines += ""
    $lines += "## Top Matches"
    $lines += ""
    $lines += "| Platform | Name | Url | Keywords | Evidence | Confidence |"
    $lines += "| --- | --- | --- | --- | ---: | ---: |"
    foreach ($record in ($Records | Sort-Object @{ Expression = { $_.Confidence }; Descending = $true }, @{ Expression = { @($_.Evidence).Count }; Descending = $true }, @{ Expression = { $_.Name } } | Select-Object -First 30)) {
        $safeName = ($record.Name -replace "\|", " ")
        $safeUrl = ($record.Url -replace "\|", "%7C")
        $safeKeywords = (($record.MatchedKeywords -join ", ") -replace "\|", " ")
        $lines += ("| {0} | {1} | {2} | {3} | {4} | {5} |" -f $record.Platform, $safeName, $safeUrl, $safeKeywords, @($record.Evidence).Count, $record.Confidence)
    }

    $lines += ""
    $lines += "## Note"
    $lines += "- 텔레그램은 공개 인덱스에 노출된 채널 위주로 수집합니다. 비공개 채널이나 비인덱싱 채널은 자동 발견되지 않을 수 있습니다."
    $lines += "- 유튜브와 네이버는 API 키가 있으면 커버리지가 더 좋아집니다."
    return ($lines -join [Environment]::NewLine)
}

function Write-DiscoveryOutputs {
    param(
        [object[]]$Records,
        [string[]]$Keywords,
        [string]$OutputDirectory
    )

    $Records = As-Array $Records

    if (-not (Test-Path -LiteralPath $OutputDirectory)) {
        New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
    }

    $runDirectory = Join-Path $OutputDirectory (Get-Date -Format "yyyyMMdd-HHmmss")
    New-Item -ItemType Directory -Path $runDirectory -Force | Out-Null

    $jsonPath = Join-Path $runDirectory "records.json"
    $csvPath = Join-Path $runDirectory "records.csv"
    $summaryPath = Join-Path $runDirectory "summary.md"

    if ($Records.Count -eq 0) {
        "[]" | Set-Content -Path $jsonPath -Encoding UTF8
        "platform,entity_type,name,handle,url,description,matched_keywords,evidence_count,evidence_preview,source_method,confidence,follower_count,retrieved_at" | Set-Content -Path $csvPath -Encoding UTF8
    }
    else {
        @($Records) | ConvertTo-Json -Depth 10 | Set-Content -Path $jsonPath -Encoding UTF8
        $Records | ForEach-Object { ConvertTo-CsvRow -Record $_ } | Export-Csv -Path $csvPath -NoTypeInformation -Encoding UTF8
    }

    (New-SummaryMarkdown -Records $Records -Keywords $Keywords) | Set-Content -Path $summaryPath -Encoding UTF8
    return [pscustomobject]@{ RunDirectory = $runDirectory; JsonPath = $jsonPath; CsvPath = $csvPath; SummaryPath = $summaryPath }
}
try {
    $config = Initialize-Config -ConfigPath $ConfigPath -Keyword $Keyword
    Write-Host ("키워드 {0}개로 수집을 시작합니다: {1}" -f $config.keywords.Count, ($config.keywords -join ", "))

    $allRecords = @()
    foreach ($keywordItem in $config.keywords) {
        if ([bool]$config.youtube.enabled) {
            Write-Host ("[YouTube] {0} 검색 중..." -f $keywordItem)
            $allRecords += Get-YouTubeChannels -Keyword $keywordItem -Config $config
        }

        if ([bool]$config.telegram.enabled) {
            Write-Host ("[Telegram] {0} 검색 중..." -f $keywordItem)
            $allRecords += Get-TelegramChannels -Keyword $keywordItem -Config $config
        }

        if ([bool]$config.naverBlog.enabled) {
            Write-Host ("[Naver Blog] {0} 검색 중..." -f $keywordItem)
            $allRecords += Get-NaverBlogs -Keyword $keywordItem -Config $config
        }
    }

    $records = As-Array (Merge-DiscoveryRecords -Records $allRecords)
    $records = As-Array ($records | Sort-Object @{ Expression = { $_.Confidence }; Descending = $true }, @{ Expression = { @($_.Evidence).Count }; Descending = $true }, @{ Expression = { $_.Platform } }, @{ Expression = { $_.Name } })

    $paths = Write-DiscoveryOutputs -Records $records -Keywords $config.keywords -OutputDirectory $OutputDirectory

    Write-Host ""
    Write-Host ("완료: 총 {0}개 대상을 정리했습니다." -f $records.Count)
    Write-Host ("JSON  : {0}" -f $paths.JsonPath)
    Write-Host ("CSV   : {0}" -f $paths.CsvPath)
    Write-Host ("요약  : {0}" -f $paths.SummaryPath)
}
catch {
    throw
    exit 1
}
















