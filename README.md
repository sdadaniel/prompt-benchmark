# prompt-benchmark

동일한 PRD(제품 요구사항)를 **서로 다른 프롬프트**로 Claude에 실행해, 비용·토큰·실행 시간·생성 코드 등을 비교하는 로컬 벤치마크 도구입니다.

## 사전 요구 사항

- **Node.js** (v18 이상)
- **Claude Code CLI** (`claude`) — [설치 가이드](https://docs.anthropic.com/en/docs/claude-code)
- **Bash** — macOS / Linux 기본 포함

## 빠른 시작

### 1단계: 저장소 클론

```bash
git clone <이 저장소 URL>
cd prompt-benchmark
```

### 2단계: PRD 파일 만들기

`docs/prd/` 폴더를 만들고 PRD 파일을 넣습니다. PRD는 Claude에게 "이걸 만들어줘"라고 알려주는 요구사항 문서입니다.

```bash
mkdir -p docs/prd
```

`docs/prd/prd1.md` 예시:

```markdown
# URL 단축 서비스

## 기능
- URL 단축 생성
- 클릭 수 추적
- 만료 기간 설정

## 서버 설정
- 포트 번호는 환경변수(PORT)로 받아야 한다.

## 웹 UI
- URL 입력 및 단축 결과 표시
- 단축 URL 목록 조회
```

### 3단계: 프롬프트 파일 만들기

`docs/prompts/` 폴더를 만들고, 비교하고 싶은 프롬프트를 넣습니다. 파일 이름은 반드시 `prompt{번호}.md` 형식이어야 합니다.

```bash
mkdir -p docs/prompts
```

예시:

```
docs/prompts/prompt1.md   # "간결하게 만들어줘" 스타일
docs/prompts/prompt2.md   # "단계별로 설계한 뒤 구현해줘" 스타일
docs/prompts/prompt3.md   # "TDD로 만들어줘" 스타일
```

> `_`로 시작하는 파일(예: `_prompt3.md`)은 실행 대상에서 **제외**됩니다. 잠시 빼고 싶은 프롬프트는 파일명 앞에 `_`를 붙이세요.
>
> **주의:** 프롬프트를 수정하거나 새로 만들 때 기존 파일을 삭제하지 마세요. 삭제하면 종합 보고서(summary)에서 해당 프롬프트의 과거 실행 데이터가 비교에서 빠져 정확한 통계가 나오지 않습니다. 대신 파일명 앞에 `_`를 붙여 비활성화하세요.

### 4단계: 실행

```bash
# 전체 프롬프트 실행 (병렬) + 리포트 자동 생성
bash scripts/start.sh

# 또는 yarn/npm 으로
yarn start
```

실행하면 이런 흐름으로 진행됩니다:

```
1. 이전 결과 정리
2. 모든 프롬프트를 병렬로 실행 (각각 Claude가 코드 생성)
3. 완료되면 자동으로 리포트 생성
```

터미널에 진행 상황이 실시간으로 표시됩니다. 각 프롬프트의 상세 로그는 아래에서 확인할 수 있습니다:

```bash
tail -f prompt-result-code/prompt1/spec/run.log
```

### 옵션

```bash
# 특정 프롬프트만 실행
bash scripts/start.sh --prompt 3

# 다른 PRD 사용 (기본: prd1.md)
bash scripts/start.sh --prd 2

# 모델 변경 (기본: sonnet)
bash scripts/start.sh opus          # opus 모델
bash scripts/start.sh haiku         # haiku 모델

# 조합도 가능
bash scripts/start.sh --prompt 3 --prd 2 opus
```

### 5단계: 결과 확인

실행이 끝나면 `report/` 폴더에 리포트가 생성됩니다. 대시보드로 확인하려면:

```bash
npx serve .
# 브라우저에서 http://localhost:3000/dashboard/index.html 접속
```

## 디렉터리 구조

```
prompt-benchmark/
├── scripts/
│   ├── start.sh              ← 유일한 진입점 (이것만 실행하면 됩니다)
│   └── _lib/                 ← 내부 스크립트 (직접 실행 X)
│       ├── run.sh
│       ├── report.sh
│       └── clean.sh
├── docs/
│   ├── prd/prd{N}.md         ← PRD 파일 (직접 추가)
│   ├── prompts/prompt{N}.md  ← 프롬프트 파일 (직접 추가)
│   └── spec.md               ← 측정 항목 상세
├── prompt-result-code/       ← 실행 결과 (자동 생성, gitignore)
├── report/                   ← 리포트 (자동 생성, gitignore)
└── dashboard/                ← 대시보드 UI
```
