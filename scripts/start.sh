#!/bin/bash
# 사용법: bash scripts/start.sh [--prompt N] [--prd N] [모델]
# 예: bash scripts/start.sh                     # 전체 프롬프트 병렬 실행 + 리포트
# 예: bash scripts/start.sh --prompt 3           # prompt3만 실행 + 리포트
# 예: bash scripts/start.sh --prd 2 opus         # prd2 + opus 모델로 전체 실행

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
LIB_DIR="$SCRIPT_DIR/_lib"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

# ─── 인자 파싱 ───
PRD_NUM=1
MODEL=""
PROMPT_NUM=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --prd) PRD_NUM="$2"; shift 2 ;;
    --prompt) PROMPT_NUM="$2"; shift 2 ;;
    *) MODEL="$1"; shift ;;
  esac
done

PRD_FILE="$ROOT_DIR/docs/prd/prd${PRD_NUM}.md"
if [ ! -f "$PRD_FILE" ]; then
  echo "❌ docs/prd/prd${PRD_NUM}.md 파일이 없습니다."
  ls "$ROOT_DIR"/docs/prd/*.md 2>/dev/null | sed 's/.*prd\([0-9]*\)\.md/  사용 가능: --prd \1/'
  exit 1
fi

PRD_TITLE=$(head -1 "$PRD_FILE" | sed 's/^#* *//')

# ─── 대상 프롬프트 결정 ───
TARGETS=""
if [ -n "$PROMPT_NUM" ]; then
  if [ ! -f "$ROOT_DIR/docs/prompts/prompt${PROMPT_NUM}.md" ]; then
    echo "❌ docs/prompts/prompt${PROMPT_NUM}.md 파일이 없습니다."
    exit 1
  fi
  TARGETS="$PROMPT_NUM"
else
  TARGETS=$(ls "$ROOT_DIR"/docs/prompts/prompt*.md 2>/dev/null | sed 's/.*prompt\([0-9]*\)\.md/\1/' | sort -n | tr '\n' ' ')
  if [ -z "$TARGETS" ]; then
    echo "❌ docs/prompts/prompt*.md 파일이 없습니다."
    exit 1
  fi
fi

TARGET_COUNT=$(echo "$TARGETS" | wc -w | xargs)

# ─── 시작 배너 ───
echo ""
echo "┏━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━┓"
echo "┃  prompt-benchmark                        ┃"
echo "┗━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━┛"
echo ""
echo "  📋 PRD:     ${PRD_TITLE} (prd${PRD_NUM}.md)"
echo "  🎯 대상:    ${TARGET_COUNT}개 프롬프트 (${TARGETS})"
echo "  🤖 모델:    ${MODEL:-sonnet} (기본)"
echo ""

# ─── 이전 결과 초기화 ───
echo "🧹 이전 결과 정리 중..."
bash "${LIB_DIR}/clean.sh"
echo ""

# ─── 병렬 실행 ───
echo "🚀 프롬프트 실행 시작"
echo "───────────────────────────────────────────"

COUNT=0
PIDS=""
MODEL_ARG=""
if [ -n "$MODEL" ]; then
  MODEL_ARG="$MODEL"
fi

for i in $TARGETS; do
  DONE_FLAG="$ROOT_DIR/prompt-result-code/prompt${i}/spec/.done"
  LOG_FILE="$ROOT_DIR/prompt-result-code/prompt${i}/spec/run.log"
  mkdir -p "$(dirname "$LOG_FILE")"
  rm -f "$DONE_FLAG"

  (
    bash "${LIB_DIR}/run.sh" --prompt "${i}" --prd "${PRD_NUM}" ${MODEL_ARG} > "$LOG_FILE" 2>&1
    touch "$DONE_FLAG"
  ) &
  PIDS="$PIDS $!"
  echo "  ▶ prompt${i} 시작 (PID: $!)"
  COUNT=$((COUNT + 1))
done

echo ""
echo "  💡 로그 확인: tail -f prompt-result-code/prompt{N}/spec/run.log"
echo ""

# ─── Ctrl+C 핸들링 ───
trap 'echo ""; echo "⛔ 중단됨. 백그라운드 프로세스 종료 중..."; kill $PIDS 2>/dev/null; exit 1' INT TERM

# ─── 완료 대기 ───
echo "⏳ ${COUNT}개 프롬프트 완료 대기 중..."
echo "───────────────────────────────────────────"

START_TIME=$(date +%s)
NOTIFIED=""
while true; do
  DONE=0
  for i in $TARGETS; do
    if [ -f "$ROOT_DIR/prompt-result-code/prompt${i}/spec/.done" ]; then
      DONE=$((DONE + 1))
      if ! echo "$NOTIFIED" | grep -q " ${i} "; then
        ELAPSED=$(( $(date +%s) - START_TIME ))
        COST=$(tail -1 "$ROOT_DIR/prompt-result-code/prompt${i}/spec/output.jsonl" 2>/dev/null | node -e "let d='';process.stdin.on('data',c=>d+=c);process.stdin.on('end',()=>{try{const o=JSON.parse(d);console.log('\$'+(o.total_cost_usd||0).toFixed(4)+' | '+((o.duration_ms||0)/1000).toFixed(0)+'s | '+(o.num_turns||0)+'턴')}catch{}})" 2>/dev/null)
        echo "  ✅ prompt${i} 완료 (${DONE}/${COUNT}) — ${COST} [+${ELAPSED}s]"
        NOTIFIED="$NOTIFIED ${i} "
      fi
    fi
  done
  if [ "$DONE" -ge "$COUNT" ]; then
    break
  fi
  sleep 3
done

TOTAL_ELAPSED=$(( $(date +%s) - START_TIME ))
echo ""
echo "───────────────────────────────────────────"
echo "✅ 전체 실행 완료 (${TOTAL_ELAPSED}초)"
echo ""

# ─── 리포트 생성 ───
echo "📊 리포트 생성 중..."
bash "${LIB_DIR}/report.sh"
echo ""
echo "┏━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━┓"
echo "┃  완료! npx serve . 로 대시보드를 확인하세요  ┃"
echo "┗━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━┛"
