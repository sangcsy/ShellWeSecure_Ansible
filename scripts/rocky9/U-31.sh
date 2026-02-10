#!/bin/bash

################################################################################
# KISA 취약점 분석: U-31
# 항목명: 홈 디렉토리 소유자 및 권한 설정
# 판단 기준(가이드):
#   양호: 홈 디렉토리 소유자가 해당 계정이고, 타 사용자(other) 쓰기 권한(o-w)이 제거된 경우
#   취약: 홈 디렉토리 소유자가 해당 계정이 아니거나, 타 사용자(other) 쓰기 권한이 부여된 경우
# 위험도: 중
################################################################################

status="양호"
current_state="모든 사용자 홈 디렉토리 소유자 및 권한이 적절합니다."
vuln_detail=""
manual_detail=""

# 유효 로그인 쉘 목록(있으면 활용)
SHELLS_FILE="/etc/shells"

is_non_login_shell() {
  local sh="$1"
  [[ -z "$sh" ]] && return 0
  # 흔한 비로그인 쉘 경로들 폭넓게 커버
  if [[ "$sh" =~ (nologin|false)$ ]]; then
    return 0
  fi
  # /etc/shells가 있으면, 목록에 없는 쉘도 비로그인 계정으로 간주(보수적)
  if [[ -f "$SHELLS_FILE" ]]; then
    grep -qxF "$sh" "$SHELLS_FILE" 2>/dev/null || return 0
  fi
  return 1
}

while IFS=: read -r user _ uid _ _ home shell; do
  # 1) 점검 제외 대상(실습용 필터)
  [[ "$uid" -lt 1000 ]] && continue
  is_non_login_shell "$shell" && continue

  # 2) 홈 경로 예외 처리
  [[ -z "$home" ]] && continue
  [[ "$home" == "/" ]] && continue   # 안전장치: 루트 디렉토리 제외

  # 3) 홈 디렉토리 존재 여부
  if [[ ! -d "$home" ]]; then
    manual_detail+="$user(미존재:$home) "
    continue
  fi

  # 4) 소유자/권한 정보 추출 (Linux: GNU stat 기준)
  owner="$(stat -c '%U' "$home" 2>/dev/null)"
  perm="$(stat -c '%a' "$home" 2>/dev/null)"

  if [[ -z "$owner" || -z "$perm" ]]; then
    manual_detail+="$user(정보불가:$home) "
    continue
  fi

  # 5) 판정: 소유자 일치 + other write(o-w) 제거 여부
  others_perm_digit="${perm: -1}"         # other 권한(0~7)
  other_write=$(( others_perm_digit & 2 )) # write 비트 포함 여부

  if [[ "$owner" != "$user" || $other_write -ne 0 ]]; then
    status="취약"
    reason=""
    [[ "$owner" != "$user" ]] && reason+="소유자불일치($owner) "
    [[ $other_write -ne 0 ]] && reason+="other쓰기권한존재($perm) "
    vuln_detail+="$user:$home[$reason] "
  fi
done < /etc/passwd

if [[ "$status" == "취약" ]]; then
  current_state="홈 디렉토리 설정 취약 사용자: $vuln_detail"
elif [[ -n "$manual_detail" ]]; then
  status="수동 확인 필요"
  current_state="홈 디렉토리 존재/정보 확인이 필요한 계정: $manual_detail"
fi

printf "%s\n%s\n" "$status" "$current_state"
