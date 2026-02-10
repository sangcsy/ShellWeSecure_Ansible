#!/bin/bash

################################################################################
# KISA 취약점 분석: U-10
# 항목명: 동일한 UID 금지
# 점검 내용: /etc/passwd 파일 내 UID가 동일한 사용자 계정 존재 여부 점검
# 판단 기준:
#   양호 : 동일한 UID로 설정된 사용자 계정이 존재하지 않는 경우
#   취약 : 동일한 UID로 설정된 사용자 계정이 존재하는 경우
# 위험도: 중
################################################################################

# 출력 규칙:
# 1번째 줄: STATUS (양호|취약|수동 확인 필요|점검 불가)
# 2번째 줄: CURRENT_STATE (요약 문자열)

status="양호"
current_state="UID 중복 점검"

PASSWD_FILE="/etc/passwd"


# /etc/passwd 존재 확인 (없으면 점검 자체가 불가에 가까움)
if [[ ! -f "$PASSWD_FILE" ]]; then
  status="점검 불가"
  current_state="/etc/passwd 파일이 존재하지 않음"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

declare -A UID_ACCOUNTS=()
DUPLICATES=()

# /etc/passwd 분석
# 형식: username:password:uid:gid:gecos:home:shell
while IFS=':' read -r user _ uid _ _ _ _; do
  [[ -z "$user" ]] && continue

  # UID 숫자 검증(포맷 이상은 수동 확인 필요)
  if [[ ! "$uid" =~ ^[0-9]+$ ]]; then
    status="수동 확인 필요"
    current_state="/etc/passwd UID 필드 포맷 이상 감지(user=${user}, uid=${uid})"
    printf "%s\n%s\n" "$status" "$current_state"
    exit 0
  fi

  if [[ -z "${UID_ACCOUNTS[$uid]+x}" ]]; then
    UID_ACCOUNTS[$uid]="$user"
  else
    UID_ACCOUNTS[$uid]="${UID_ACCOUNTS[$uid]},$user"
  fi
done < "$PASSWD_FILE"

# 중복 UID 확인(콤마 포함이면 2개 이상)
for uid in "${!UID_ACCOUNTS[@]}"; do
  if [[ "${UID_ACCOUNTS[$uid]}" == *,* ]]; then
    DUPLICATES+=("UID=${uid}(${UID_ACCOUNTS[$uid]})")
  fi
done

# 최종 판정 (가이드대로: 중복 존재=취약)
if [[ ${#DUPLICATES[@]} -eq 0 ]]; then
  status="양호"
  current_state="동일한 UID로 설정된 사용자 계정 없음"
else
  status="취약"
  list=$(IFS='; '; echo "${DUPLICATES[*]}")
  current_state="동일한 UID를 가진 사용자 계정 존재: ${list} (UID 중복 해소 필요)"
fi

printf "%s\n%s\n" "$status" "$current_state"
