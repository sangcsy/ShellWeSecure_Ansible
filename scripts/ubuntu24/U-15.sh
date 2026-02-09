#!/bin/bash

################################################################################
# KISA 취약점 분석: U-15
# 항목명: 파일 및 디렉터리 소유자 설정
# 점검 내용: 소유자가 존재하지 않는 파일 및 디렉터리의 존재 여부 점검
# 판단 기준:
#   양호: 소유자가 존재하지 않는 파일 및 디렉터리가 존재하지 않는 경우
#   취약: 소유자가 존재하지 않는 파일 및 디렉터리가 존재하는 경우
# 위험도: 상
################################################################################

status="양호"
current_state="nouser/nogroup 파일 및 디렉터리 없음"

count=0
samples=()

# 가상 FS 제외하고 nouser/nogroup 탐색
while IFS= read -r p; do
  ((count++))
  if (( ${#samples[@]} < 5 )); then
    samples+=("$p")
  fi
done < <(
  find / \
    \( -path /proc -o -path /sys -o -path /dev -o -path /run \) -prune -o \
    \( -nouser -o -nogroup \) -print 2>/dev/null
)

if (( count > 0 )); then
  status="취약"
  sample_one_line="$(printf "%s\n" "${samples[@]}" | tr '\n' ';')"
  current_state="nouser/nogroup 파일 또는 디렉터리 발견(총 ${count}개, 상위 5개): ${sample_one_line}"
else
  status="양호"
  current_state="nouser/nogroup 파일 및 디렉터리 없음"
fi

printf "%s\n%s\n" "$status" "$current_state"