# START HERE

이 폴더는 다른 로컬 머신에 그대로 복사해서 쓸 수 있게 만든 배포 패키지입니다.

## Windows에서 실행

1. 폴더 압축을 풉니다.
2. `RUN-Windows.bat`를 더블클릭합니다.
3. 처음 실행이면 `config.json`이 자동 생성됩니다.
4. 결과는 `output` 폴더에 저장됩니다.

## macOS에서 실행

1. PowerShell 7 이상을 설치합니다. 현재 패키지는 macOS용 `pwsh` 실행을 기준으로 맞춰져 있습니다.
2. 터미널을 엽니다.
3. `cd ` 까지 입력한 뒤 이 폴더를 터미널로 드래그하고 엔터를 누릅니다.
4. 아래 명령을 실행합니다.

```bash
pwsh -File ./Run-Scout.ps1
```

## 설정 파일

- `config.sample.json`은 예시 파일입니다.
- `config.json`이 없으면 첫 실행 때 자동 생성됩니다.
- 키워드나 API 키를 바꾸려면 `config.json`을 수정하면 됩니다.

## 포함 파일

- `Invoke-CoinChannelScout.ps1`: 메인 수집기
- `Run-Scout.ps1`: 배포용 실행 런처
- `RUN-Windows.bat`: 윈도우 더블클릭 실행기
- `config.sample.json`: 기본 설정 예시
- `README.md`: 전체 설명

