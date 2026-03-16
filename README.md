# Coin Channel Scout

`코인 선물` 같은 키워드가 들어간 유튜브 채널, 텔레그램 공개 채널, 네이버 블로그를 한 번에 모아 `JSON`, `CSV`, `Markdown 요약`으로 정리하는 PowerShell 봇입니다.

## 특징

- Windows에서는 PowerShell 5.1 또는 PowerShell 7+, macOS에서는 PowerShell 7+에서 실행할 수 있습니다.
- 유튜브는 `YouTube Data API` 키가 있으면 공식 채널 검색을 사용합니다.
- 네이버 블로그는 `Naver Search API` 키가 있으면 공식 검색 결과를 사용합니다.
- 텔레그램은 공개 인덱스에 잡히는 채널을 대상으로 `t.me` 미리보기 페이지까지 확인해 후보를 정리합니다.
- 결과는 URL 기준으로 중복 제거하고, 어떤 키워드와 어떤 근거로 잡혔는지 함께 저장합니다.

## 파일

- `Invoke-CoinChannelScout.ps1`: 메인 실행 스크립트
- `config.sample.json`: 설정 예시
- `output/<timestamp>/records.json`: 원본 구조화 결과
- `output/<timestamp>/records.csv`: 엑셀용 평면 결과
- `output/<timestamp>/summary.md`: 플랫폼별 요약

## 빠른 시작

1. `config.sample.json`을 복사해서 `config.json`으로 만듭니다.
2. API 키가 있으면 `config.json`에 넣고, 없으면 비워둬도 됩니다.
3. Windows에서는 아래처럼 실행하고, macOS에서는 `pwsh -File ./Invoke-CoinChannelScout.ps1`로 실행합니다.

```powershell
powershell -ExecutionPolicy Bypass -File .\coin-channel-scout\Invoke-CoinChannelScout.ps1
```

키워드를 직접 넘기고 싶으면:

```powershell
powershell -ExecutionPolicy Bypass -File .\coin-channel-scout\Invoke-CoinChannelScout.ps1 -Keyword "코인 선물","비트코인 선물"
```

특정 플랫폼을 끄고 싶으면:

```powershell
powershell -ExecutionPolicy Bypass -File .\coin-channel-scout\Invoke-CoinChannelScout.ps1 -SkipTelegram
```

## 환경 변수

설정 파일 대신 아래 환경 변수를 써도 됩니다.

- `YOUTUBE_API_KEY`
- `NAVER_CLIENT_ID`
- `NAVER_CLIENT_SECRET`
- `COIN_SCOUT_KEYWORDS`

## 수집 방식

### YouTube

- API 키가 있으면 `search.list`로 `type=channel` 검색을 하고, `channels.list`로 상세 채널 정보를 보강합니다.
- API 키가 없으면 `Bing site search`를 보조 수단으로 사용합니다.

### Telegram

- 공개 검색 엔진에 노출된 `t.me` 또는 `telegram.me` 채널 URL을 모은 뒤, `https://t.me/s/<채널명>` 미리보기 페이지를 다시 읽어 키워드가 실제로 보이는지 점검합니다.
- 따라서 비공개 채널, 검색 엔진에 안 잡히는 채널, 최근 생성 채널은 누락될 수 있습니다.

### Naver Blog

- API 키가 있으면 네이버 블로그 검색 API 결과를 받아 같은 블로그로 묶습니다.
- API 키가 없으면 네이버 블로그 검색 결과 페이지에서 후보 URL을 추출합니다.

## 한계

- `모든 채널`을 100% 보장할 수는 없습니다. 각 플랫폼의 검색 랭킹, 공개 여부, 인덱싱 상태에 따라 빠질 수 있습니다.
- 텔레그램은 공식 Bot API만으로 전체 공개 채널 검색이 어렵기 때문에, 이 스크립트는 공개 인덱스 기반 수집으로 설계되어 있습니다.
- 유튜브와 네이버는 API 키를 넣는 편이 결과 품질이 훨씬 좋습니다.

## 참고 문서

- [YouTube Data API search.list](https://developers.google.com/youtube/v3/docs/search/list)
- [YouTube Data API channels.list](https://developers.google.com/youtube/v3/docs/channels/list)
- [Naver Search API](https://developers.naver.com/docs/serviceapi/search/blog/blog.md)
- [Telegram API messages.searchGlobal](https://core.telegram.org/method/messages.searchGlobal)
- [Telegram API channels.searchPosts](https://core.telegram.org/method/channels.searchPosts)

## GitHub 업로드

이 프로젝트는 `config.sample.json`만 저장소에 올리고, 실제 키가 들어갈 수 있는 `config.json`과 실행 결과물 `output/`은 `.gitignore`로 제외하도록 설정했습니다.

`git`이 설치된 PC에서 아래 순서로 올리면 됩니다.

```powershell
cd .\coin-channel-scout
git init
git add .
git commit -m "Initial commit"
git branch -M main
git remote add origin <YOUR_GITHUB_REPO_URL>
git push -u origin main
```

