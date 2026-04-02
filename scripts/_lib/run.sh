#!/bin/bash
# 사용법: bash run.sh [--prompt N] [--prd N] [모델]
# 예: bash run.sh                  # 전체 프롬프트 실행
# 예: bash run.sh --prompt 3       # prompt3만 실행
# 예: bash run.sh --prompt 3 sonnet
# 예: bash run.sh --prompt 3 --prd 2

MODEL="sonnet"
PRD_NUM=1
i=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --prompt) i="$2"; shift 2 ;;
    --prd) PRD_NUM="$2"; shift 2 ;;
    *) MODEL="$1"; shift ;;
  esac
done

MODEL_ARG=""
case "$MODEL" in
  sonnet) MODEL_ARG="--model claude-sonnet-4-6" ;;
  opus)   MODEL_ARG="--model claude-opus-4-6" ;;
  haiku)  MODEL_ARG="--model claude-haiku-4-5-20251001" ;;
  *)      MODEL_ARG="--model $MODEL" ;;
esac
ROOT_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
PRD_FILE="$ROOT_DIR/docs/prd/prd${PRD_NUM}.md"

if [ ! -f "$PRD_FILE" ]; then
  echo "docs/prd/prd${PRD_NUM}.md 파일이 없습니다."
  exit 1
fi

run_prompt() {
  local num=$1
  local WORK_DIR="$ROOT_DIR/prompt-result-code/prompt${num}"
  local RULE="[절대 규칙]
1. 현재 작업 디렉토리는 ${WORK_DIR} 이다. 모든 파일 경로는 반드시 이 경로를 기준으로 사용하라. 다른 경로에 파일을 생성하지 마라.
2. 현재 작업 디렉토리 외부의 파일을 읽거나 참조하지 마라. 특히 ../prompt*, ../docs/prompts/ 등 다른 프롬프트나 다른 에이전트의 결과물을 절대 참고하지 마라.
3. 모든 코드 파일은 반드시 ${WORK_DIR}/src/ 디렉토리 안에 생성하라. package.json, 설정 파일, 데이터 파일 등 프로젝트의 모든 파일은 예외 없이 src/ 하위에 위치해야 한다. src/ 외부에 파일을 생성하지 마라."

  mkdir -p "$WORK_DIR/src" "$WORK_DIR/spec"

  echo "$PRD_NUM" > "$WORK_DIR/spec/_prd_num"

  local PROMPT_FILE="$WORK_DIR/spec/_prompt.txt"
  {
    cat "$ROOT_DIR/docs/prompts/prompt${num}.md"
    echo ""
    echo "$RULE"
  } > "$PROMPT_FILE"

  cd "$WORK_DIR"

  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  echo "  prompt${num} 실행 시작"
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

  cat "$PRD_FILE" | claude $MODEL_ARG --output-format stream-json --verbose --dangerously-skip-permissions \
    --system-prompt "$(cat spec/_prompt.txt)" \
    | tee spec/output.jsonl \
    | node -e "
const rl = require('readline').createInterface({ input: process.stdin });
rl.on('line', line => {
  if (!line.trim()) return;
  try {
    const obj = JSON.parse(line);
    const t = obj.type || '';
    if (t === 'assistant') {
      for (const block of (obj.message?.content || [])) {
        if (block.type === 'text') {
          let text = block.text;
          if (text.length > 200) text = text.slice(0, 200) + '...';
          console.log('  💬 ' + text);
        } else if (block.type === 'tool_use') {
          const name = block.name || '';
          const inp = block.input || {};
          let detail = '';
          if (inp.command) detail = inp.command.slice(0, 80);
          else if (inp.file_path) detail = inp.file_path.split('/').pop();
          else if (inp.prompt) detail = inp.prompt.slice(0, 60) + '...';
          console.log('  🔧 ' + name + ': ' + detail);
        }
      }
    } else if (t === 'result') {
      const cost = obj.total_cost_usd || 0;
      const dur = (obj.duration_ms || 0) / 1000;
      const turns = obj.num_turns || 0;
      const outTok = (obj.usage || {}).output_tokens || 0;
      console.log();
      console.log('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━');
      console.log('  ✅ 완료!');
      console.log('  ⏱  ' + dur.toFixed(1) + '초 | 💰 \$' + cost.toFixed(4) + ' | 🔄 ' + turns + '턴 | 📝 ' + outTok + ' tokens');
      console.log('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━');
    }
  } catch {}
});
"
}

if [ -n "$i" ]; then
  if [ ! -f "$ROOT_DIR/docs/prompts/prompt${i}.md" ]; then
    echo "docs/prompts/prompt${i}.md 파일이 없습니다."
    exit 1
  fi
  run_prompt "$i"
else
  found=0
  for f in "$ROOT_DIR/docs/prompts"/prompt*.md; do
    num=$(basename "$f" | sed 's/prompt\([0-9]*\)\.md/\1/')
    found=1
    run_prompt "$num"
  done
  if [ "$found" -eq 0 ]; then
    echo "docs/prompts/ 에 프롬프트 파일이 없습니다."
    exit 1
  fi
fi
