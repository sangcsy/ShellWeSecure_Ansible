#!/bin/bash

################################################################################
# KISA 취약점 분석: U-30
# 항목명: UMASK 설정 관리
# 점검 내용: 시스템 기본 UMASK 설정 확인
#
# (채점/실습 기준 - 피드백 반영)
#   양호: UMASK 값이 022 또는 027
#   취약: 그 외 값(022 미만 포함) 또는 설정 미존재
#
# 위험도: 중
################################################################################

# 출력 규칙:
# 1번째 줄: status (양호|취약|수동 확인 필요|점검 불가)
# 2번째 줄: current_state (요약 문자열)

status="취약"
current_state="UMASK 점검 실패"

PROFILE_FILE="/etc/profile"
BASHRC_FILE="/etc/bashrc"
LOGIN_DEFS="/etc/login.defs"

# UMASK 설정 추출 (주석 제외)
# - /etc/profile, /etc/bashrc: "umask 022"
# - /etc/login.defs: "UMASK 022"
umask_value="$(
  grep -Ehi '^[[:space:]]*(umask|UMASK)[[:space:]=]+[0-9]{3}' \
    "$PROFILE_FILE" "$BASHRC_FILE" "$LOGIN_DEFS" 2>/dev/null \
  | grep -vE '^[[:space:]]*#' \
  | head -1 \
  | grep -oE '[0-9]{3}'
)"

if [[ -z "$umask_value" ]]; then
  status="취약"
  current_state="전역 설정 파일(/etc/profile, /etc/bashrc, /etc/login.defs)에서 UMASK 설정을 찾을 수 없습니다."
else
  # 피드백 반영: 022 또는 027만 양호로 인정
  if [[ "$umask_value" == "022" || "$umask_value" == "027" ]]; then
    status="양호"
    current_state="시스템 UMASK 값이 관리 기준(022 또는 027)에 부합합니다. (UMASK=$umask_value)"
  else
    status="취약"
    # 왜 취약인지 구분해서 출력
    if (( 8#$umask_value < 8#022 )); then
      current_state="시스템 UMASK 값이 022 미만입니다. (UMASK=$umask_value, 권고: 022 또는 027)"
    else
      current_state="시스템 UMASK 값이 관리 기준(022, 027)을 벗어납니다. (UMASK=$umask_value)"
    fi
  fi
fi

printf "%s\n%s\n" "$status" "$current_state"
