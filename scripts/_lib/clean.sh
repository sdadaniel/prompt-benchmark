#!/bin/bash

ROOT_DIR="$(cd "$(dirname "$0")/../.." && pwd)"

rm -rf "$ROOT_DIR"/prompt-result-code/*/
echo "prompt-result-code/ 내 결과물이 삭제되었습니다."
