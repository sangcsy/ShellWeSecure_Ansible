#!/bin/bash

################################################################################
# KISA 취약점 분석: U-05
# 항목명: root 이외의 UID가 '0' 금지
# 점검 내용: /etc/passwd에서 root 이외의 계정이 UID=0을 가지는지 점검
# 판단 기준:
#   양호: root 계정만 UID=0
#   취약: root 이외의 계정이 UID=0
# 위험도: 상
################################################################################

# 출력 규칙:
# 1번째 줄: STATUS (양호|취약|수동 확인 필요|점검 불가)
# 2번째 줄: CURRENT_STATE (요약 문자열)

status="양호"
current_state="UID=0 계정 점검"

PASSWD_FILE="/etc/passwd"

# root 권한 필요
if [[ $EUID -ne 0 ]]; then
  status="점검 불가"
  current_state="root 권한 필요(sudo로 실행)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# passwd 파일 확인
if [[ ! -f "$PASSWD_FILE" ]]; then
  status="수동 확인 필요"
  current_state="/etc/passwd 파일이 존재하지 않음"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

DUPLICATE_UID_ZERO=()

# /etc/passwd 분석
# 형식: username:password:uid:gid:gecos:home:shell
while IFS=':' read -r user _ uid _ _ _ _; do
  [[ -z "$user" ]] && continue
  [[ "$user" =~ ^# ]] && continue

  if [[ "$uid" -eq 0 && "$user" != "root" ]]; then
    DUPLICATE_UID_ZERO+=("$user")
  fi
done < "$PASSWD_FILE"

# 최종 판정
if [[ ${#DUPLICATE_UID_ZERO[@]} -eq 0 ]]; then
  status="양호"
  current_state="root 계정만 UID=0을 보유"
else
  status="취약"
  users=$(IFS=', '; echo "${DUPLICATE_UID_ZERO[*]}")
  current_state="root 이외 UID=0 계정 존재: ${users}"
fi

printf "%s\n%s\n" "$status" "$current_state"