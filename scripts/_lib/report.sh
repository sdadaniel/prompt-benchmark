#!/bin/bash
# 각 prompt의 output.jsonl에서 결과를 추출하여 report/data.json 생성

ROOT_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
REPORT_DIR="$ROOT_DIR/report/report_${TIMESTAMP}"
mkdir -p "$REPORT_DIR"

# index.html 복사
cp "$ROOT_DIR/dashboard/_template.html" "$REPORT_DIR/index.html"

# PRD 내용 읽기 (실제 실행에 사용된 PRD)
PRD_NUM="1"
for dir in "$ROOT_DIR"/prompt-result-code/prompt*/; do
  if [ -f "$dir/spec/_prd_num" ]; then
    PRD_NUM=$(cat "$dir/spec/_prd_num")
    break
  fi
done
PRD_FILE="$ROOT_DIR/docs/prd/prd${PRD_NUM}.md"
PRD_CONTENT='""'
if [ -f "$PRD_FILE" ]; then
  PRD_CONTENT=$(node -e "const fs=require('fs');console.log(JSON.stringify(fs.readFileSync('$PRD_FILE','utf8')))" 2>/dev/null)
fi

echo "{\"prd\": ${PRD_CONTENT}, \"prompts\": [" > "$REPORT_DIR/data.json"

FIRST=true
for dir in "$ROOT_DIR"/prompt-result-code/prompt*/; do
  [ ! -d "$dir" ] && continue
  i=$(basename "$dir" | sed 's/prompt//')
  JSONL="$dir/spec/output.jsonl"
  [ ! -f "$JSONL" ] && continue

  PROMPT_NAME="prompt${i}"
  PROMPT_FILE="$ROOT_DIR/docs/prompts/prompt${i}.md"
  PROMPT_TITLE=""
  if [ -f "$PROMPT_FILE" ]; then
    PROMPT_TITLE=$(head -1 "$PROMPT_FILE" | sed 's/^#* *//')
  fi

  # 마지막 라인에서 결과 추출
  LAST_LINE=$(tail -1 "$JSONL")

  DATA=$(echo "$LAST_LINE" | node -e "
const fs = require('fs');
const path = require('path');
let d = '';
process.stdin.on('data', c => d += c);
process.stdin.on('end', () => {
  try {
    const obj = JSON.parse(d);
    const usage = obj.modelUsage || {};
    const model = Object.values(usage)[0] || {};
    const srcDir = '${dir}src';

    let fileCount = 0, lineCount = 0;
    function walk(dir) {
      if (!fs.existsSync(dir)) return;
      for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
        if (entry.name === 'node_modules') continue;
        const full = path.join(dir, entry.name);
        if (entry.isDirectory()) { walk(full); }
        else {
          fileCount++;
          try { lineCount += fs.readFileSync(full, 'utf8').split('\\n').length; } catch {}
        }
      }
    }
    walk(srcDir);

    let promptContent = '';
    try { promptContent = fs.readFileSync('${PROMPT_FILE}', 'utf8'); } catch {}

    console.log(JSON.stringify({
      name: '${PROMPT_NAME}',
      title: '${PROMPT_TITLE}',
      prompt_content: promptContent,
      duration_sec: Math.round((obj.duration_ms || 0) / 100) / 10,
      num_turns: obj.num_turns || 0,
      cost_usd: Math.round((obj.total_cost_usd || 0) * 10000) / 10000,
      input_tokens: model.inputTokens || 0,
      output_tokens: model.outputTokens || 0,
      cache_read_tokens: model.cacheReadInputTokens || 0,
      cache_creation_tokens: model.cacheCreationInputTokens || 0,
      result: obj.result || '',
      file_count: fileCount,
      line_count: lineCount,
      stop_reason: obj.stop_reason || '',
      permission_denials: (obj.permission_denials || []).length
    }));
  } catch {}
});
" 2>/dev/null)

  if [ -n "$DATA" ]; then
    if [ "$FIRST" = true ]; then
      FIRST=false
    else
      echo "," >> "$REPORT_DIR/data.json"
    fi
    echo "$DATA" >> "$REPORT_DIR/data.json"
  fi
done

echo "]," >> "$REPORT_DIR/data.json"

# AI 분석 생성
echo "AI 분석 생성 중..."
AI_REPORT=$(cat "$REPORT_DIR/data.json" | node -e "
let d = '';
process.stdin.on('data', c => d += c);
process.stdin.on('end', () => {
  try {
    const data = JSON.parse(d + '\"ai_report\": \"\"}');
    const lines = [];
    for (const p of (data.prompts || [])) {
      lines.push(p.name + ' (' + (p.title || '') + '):');
      lines.push('  cost=\$' + (p.cost_usd || 0).toFixed(4) + ', time=' + p.duration_sec + 's, turns=' + p.num_turns + ', files=' + p.file_count + ', loc=' + p.line_count);
      lines.push('  cache_hit=' + (p.cache_read_tokens || 0) + ', cache_create=' + (p.cache_creation_tokens || 0));
      lines.push('  output_tokens=' + p.output_tokens);
      lines.push('');
    }
    console.log(lines.join('\\n'));
  } catch {}
});
" 2>/dev/null)

AI_ANALYSIS=$(echo "$AI_REPORT" | claude --print --model claude-sonnet-4-6 --system-prompt "당신은 프롬프트 성능 분석가입니다. 아래는 동일한 PRD를 서로 다른 프롬프트로 실행한 결과입니다. 다음 관점에서 분석해주세요:

1. 종합 순위 (가성비 기준)
2. 각 프롬프트별 한줄 평가
3. 비용 효율성 분석 (캐시 히트, 턴 수 관점)
4. 핵심 인사이트 (놀라운 발견, 반직관적 결과)
5. 다음 테스트를 위한 제안

마크다운 형식으로, 한국어로, 간결하게 작성하세요." 2>/dev/null)

# AI 분석을 JSON으로 인코딩
AI_JSON=$(echo "$AI_ANALYSIS" | node -e "let d='';process.stdin.on('data',c=>d+=c);process.stdin.on('end',()=>console.log(JSON.stringify(d)))")

echo "\"ai_report\": ${AI_JSON}," >> "$REPORT_DIR/data.json"

# 코드 리뷰 생성
echo "코드 리뷰 생성 중..."
CODE_SUMMARY=$(node -e "
const fs = require('fs');
const path = require('path');
const root = '$ROOT_DIR/prompt-result-code';
const results = [];
if (!fs.existsSync(root)) { console.log(''); process.exit(0); }
const dirs = fs.readdirSync(root).filter(d => d.startsWith('prompt')).sort();
for (const d of dirs) {
  const src = path.join(root, d, 'src');
  if (!fs.existsSync(src)) {
    results.push('### ' + d + '\n파일 없음 (코드 미생성)\n');
    continue;
  }
  const files = [];
  function walk(dir) {
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
      if (entry.name === 'node_modules') continue;
      const full = path.join(dir, entry.name);
      if (entry.isDirectory()) { walk(full); }
      else {
        const rel = path.relative(src, full);
        try {
          let content = fs.readFileSync(full, 'utf8');
          if (content.length > 3000) content = content.slice(0, 3000) + '\n... (truncated)';
          files.push('--- ' + rel + ' ---\n' + content);
        } catch {}
      }
    }
  }
  walk(src);
  results.push('### ' + d + '\n' + files.join('\n'));
}
console.log(results.join('\n\n'));
" 2>/dev/null)

PRD_TEXT=$(cat "$PRD_FILE" 2>/dev/null)

CODE_REVIEW=$(echo "$CODE_SUMMARY" | claude --print --model claude-sonnet-4-6 --system-prompt "당신은 시니어 코드 리뷰어입니다. 아래는 동일한 PRD를 서로 다른 프롬프트로 구현한 코드입니다.

PRD:
${PRD_TEXT}

각 prompt에 대해 아래 항목을 평가하세요. 점수는 10점 만점.

## 평가 항목
1. **실행 가능성** (10점) - 서버가 뜨고 정상 동작하는가
2. **PRD 충족도** (10점) - 요구된 기능이 모두 구현되었는가
3. **UI 완성도** (10점) - 웹 UI가 있고 CSS가 적용되어 사용 가능한가
4. **코드 구조** (10점) - 파일 분리, 모듈화, 가독성
5. **에러 처리** (10점) - 예외 상황 대응, 입력 검증
6. **보안** (10점) - 인젝션 방지, rate limit 등

## 출력 형식

각 prompt별로:
- 항목별 점수와 한줄 사유
- 총점 (/60)
- 한줄 총평

마지막에 종합 순위표를 작성하세요.

마크다운, 한국어, 간결하게." 2>/dev/null)

CODE_REVIEW_JSON=$(echo "$CODE_REVIEW" | node -e "let d='';process.stdin.on('data',c=>d+=c);process.stdin.on('end',()=>console.log(JSON.stringify(d)))")

echo "\"code_review\": ${CODE_REVIEW_JSON}}" >> "$REPORT_DIR/data.json"

# 리포트 목록 JSON 생성 (PRD별 그룹핑)
node -e "
const fs = require('fs');
const path = require('path');
const reportRoot = '$ROOT_DIR/report';
const dirs = fs.readdirSync(reportRoot)
  .filter(d => d.startsWith('report_') && fs.statSync(path.join(reportRoot, d)).isDirectory())
  .sort().reverse();

const prdGroups = {};
for (const name of dirs) {
  const dataFile = path.join(reportRoot, name, 'data.json');
  let prompts = 0, cost = 0, prdText = '', prdTitle = '';
  if (fs.existsSync(dataFile)) {
    try {
      const data = JSON.parse(fs.readFileSync(dataFile, 'utf8'));
      const ps = data.prompts || [];
      prompts = ps.length;
      cost = ps.reduce((s, p) => s + (p.cost_usd || 0), 0);
      prdText = data.prd || '';
      for (const line of prdText.split('\n')) {
        const t = line.trim().replace(/^#+\s*/, '').trim();
        if (t) { prdTitle = t; break; }
      }
    } catch {}
  }
  const key = prdTitle || 'unknown';
  if (!prdGroups[key]) {
    prdGroups[key] = { title: prdTitle || 'Unknown PRD', prd_preview: prdText.slice(0, 200), reports: [] };
  }
  prdGroups[key].reports.push({ dir: name, prompts, cost: Math.round(cost * 10000) / 10000 });
}

fs.writeFileSync(path.join(reportRoot, 'reports.json'), JSON.stringify(Object.values(prdGroups)));
"

echo "report/report_${TIMESTAMP}/ 생성 완료"
