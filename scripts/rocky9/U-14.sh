#!/bin/bash

################################################################################
# KISA 취약점 분석: U-14
# 항목명: root 홈, 패스 디렉터리 권한 및 패스 설정
# 점검 내용: root 계정의 PATH 환경변수에 “.”(마침표)이 포함 여부 점검
# 판단 기준:
#   양호: PATH 환경변수에 “.” 이 맨 앞이나 중간에 포함되지 않은 경우
#   취약: PATH 환경변수에 “.” 이 맨 앞이나 중간에 포함된 경우
# 위험도: 상
# ※ 주의:
#   sudo -i 로 획득한 PATH는 실제 root 로그인 환경(su -)과
#   차이가 있을 수 있으며, secure_path 설정의 영향을 받을 수 있음
################################################################################

# 출력 규칙:
# 1번째 줄: STATUS (양호|취약|수동 확인 필요|점검 불가)
# 2번째 줄: CURRENT_STATE (요약 문자열)

status="양호"
current_state="root PATH에 '.'(앞/중간) 및 빈 엔트리 없음"

get_root_path() {
  local p=""

  # 1) 현재 root로 실행 중이면 현재 PATH 사용
  if [[ $EUID -eq 0 ]]; then
    p="$PATH"
  fi

  # 2) sudo 가능 시 root 로그인 환경 PATH 시도
  if [[ -z "$p" ]] && command -v sudo >/dev/null 2>&1; then
    p="$(sudo -n -i sh -lc 'printf "%s" "$PATH"' 2>/dev/null || true)"
  fi

  # 개행 제거
  p="$(printf "%s" "$p" | tr -d '\r\n')"
  printf "%s" "$p"
}

root_path="$(get_root_path)"

# PATH 확인 실패 시
if [[ -z "$root_path" ]]; then
  status="점검 불가"
  current_state="root PATH 확인 실패(root 권한 또는 sudo -n 불가)"
else
  issues=()

  # 1. "." 이 맨 앞에 존재
  if [[ "$root_path" == .* ]]; then
    issues+=("PATH 맨 앞에 '.' 포함")
  fi

  # 2. "." 이 중간에 존재
  if [[ "$root_path" == *":.:"* ]]; then
    issues+=("PATH 중간에 '.' 포함")
  fi

  # 3. 빈 엔트리 존재(:: / 시작 ':' / 끝 ':')
  if [[ ":$root_path:" == *"::"* ]]; then
    issues+=("PATH에 빈 엔트리(::) 존재(현재 디렉터리 포함 효과)")
  fi

  # 취약 사유 존재 시
  if (( ${#issues[@]} > 0 )); then
    status="취약"
    current_state="root PATH 취약: ${issues[*]} (PATH=${root_path})"
  fi
fi

printf "%s\n%s\n" "$status" "$current_state"