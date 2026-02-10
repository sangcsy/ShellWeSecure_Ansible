#!/bin/bash

################################################################################
# KISA 취약점 분석: U-06
# 항목명: 사용자 계정 su 기능 제한
# 점검 내용: su 명령어 사용을 특정 그룹(wheel)에만 허용하도록 제한되어 있는지 점검
#
# 판단 기준(KISA):
#   양호: su 명령어를 특정 그룹에 속한 사용자만 사용하도록 제한된 경우
#   취약: su 명령어를 모든 사용자가 사용하도록 설정된 경우
#
# 점검 포인트(가이드):
#   1) /etc/pam.d/su 에 pam_wheel.so 적용 여부
#      - auth required pam_wheel.so use_uid
#      - auth required pam_wheel.so group=wheel
#   2) /etc/group 에 wheel 그룹 존재 및 구성원
#   3) /usr/bin/su (또는 /bin/su) 의 그룹/권한
#      - chgrp wheel /usr/bin/su
#      - chmod 4750 /usr/bin/su (권장)
#
# 출력 규칙:
#   1번째 줄: STATUS (양호|취약|수동 확인 필요|점검 불가)
#   2번째 줄: CURRENT_STATE (요약 문자열)
################################################################################

status="수동 확인 필요"
current_state="su 제한 설정 확인"

PAM_SU="/etc/pam.d/su"
GROUP_FILE="/etc/group"

# su 경로: 가이드에 맞춰 /usr/bin/su 우선, 없으면 /bin/su
SU_BIN="/usr/bin/su"
[[ -f "$SU_BIN" ]] || SU_BIN="/bin/su"

# root 권한(정책상 sudo 실행 전제)
if [[ $EUID -ne 0 ]]; then
  status="점검 불가"
  current_state="root 권한 필요(sudo로 실행)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# su 바이너리 존재 확인
if [[ ! -f "$SU_BIN" ]]; then
  status="수동 확인 필요"
  current_state="su 바이너리 없음(/usr/bin/su 또는 /bin/su)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# su 권한/그룹 확인
su_perm="$(stat -c '%a' "$SU_BIN" 2>/dev/null || echo "")"
su_group="$(stat -c '%G' "$SU_BIN" 2>/dev/null || echo "")"

# wheel 그룹 존재/멤버 확인
wheel_exists=0
wheel_members=""
if [[ -f "$GROUP_FILE" ]] && grep -qE '^[[:space:]]*wheel:' "$GROUP_FILE" 2>/dev/null; then
  wheel_exists=1
  wheel_members="$(awk -F: '$1=="wheel"{print $4}' "$GROUP_FILE" 2>/dev/null)"
fi

# 1) PAM 기반 제한 확인 (가이드: /etc/pam.d/su 의 pam_wheel.so)
pam_wheel_active=0
pam_wheel_line=""
pam_wheel_group=""

if [[ -f "$PAM_SU" ]]; then
  # 주석 제외 + "auth required ... pam_wheel.so" 형태만 인정 (존재만으로 양호 판정 방지)
  pam_wheel_line="$(
    awk '
      /^[[:space:]]*#/ {next}
      $1=="auth" && $2=="required" && $3 ~ /pam_wheel\.so$/ {print; exit}
    ' "$PAM_SU" 2>/dev/null
  )"

  if [[ -n "$pam_wheel_line" ]]; then
    pam_wheel_active=1
    # group=wheel 지정이 있으면 그 값을 추출, 없으면 기본 wheel로 간주(가이드 권장 그룹)
    pam_wheel_group="$(echo "$pam_wheel_line" | grep -oE 'group=[^[:space:]]+' | head -n1 | cut -d= -f2)"
    [[ -n "$pam_wheel_group" ]] || pam_wheel_group="wheel"
  fi
fi

# === 판정 로직 ===
# A) PAM 적용 중인 경우(가이드 "PAM 모듈 이용 중인 경우")
#    - pam_wheel_active=1 이면 '특정 그룹 제한'이 걸린 것으로 보고 양호
#    - 단, wheel 그룹이 실제로 존재하는지까지 확인(없으면 수동 확인 필요)
if [[ "$pam_wheel_active" -eq 1 ]]; then
  if [[ "$pam_wheel_group" == "wheel" && "$wheel_exists" -eq 0 ]]; then
    status="수동 확인 필요"
    current_state="pam_wheel 적용(pam='${pam_wheel_line}')이나 wheel 그룹 미존재(/etc/group 확인). su_perm=${su_perm}, su_group=${su_group}"
    printf "%s\n%s\n" "$status" "$current_state"
    exit 0
  fi

  status="양호"
  current_state="PAM으로 su 제한 적용(pam='${pam_wheel_line}', group=${pam_wheel_group}). su_perm=${su_perm}, su_group=${su_group}"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# B) PAM 미적용인 경우(가이드 "PAM 모듈 이용 중이지 않을 경우")
#    - wheel 그룹 존재
#    - su 바이너리의 그룹이 wheel
#    - su 권한이 4750(권장) 또는 others 실행 불가(setuid + group 실행)
#
# 권장: chmod 4750 /usr/bin/su  => 4750
# 유사 허용: 4710(예: rws--x---) 처럼 others 실행 불가 + group 실행 가능
restricted_by_perm=0

# others 실행 비트 확인(마지막 자리)
others_digit="${su_perm: -1}"
others_exec=0
case "$others_digit" in
  1|3|5|7) others_exec=1 ;;
esac

if [[ "$wheel_exists" -eq 1 && "$su_group" == "wheel" ]]; then
  case "$su_perm" in
    4750|04750|4710|04710)
      restricted_by_perm=1
      ;;
    *)
      restricted_by_perm=0
      ;;
  esac
fi

if [[ "$restricted_by_perm" -eq 1 ]]; then
  status="양호"
  current_state="권한/그룹으로 su 제한 적용(su=${SU_BIN}, perm=${su_perm}, group=${su_group}, wheel_members=${wheel_members:-없음})"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# C) 여기까지 왔으면 제한 근거가 부족
# - others 실행 가능이면 '모든 사용자 su 가능' 쪽이므로 취약
# - others 실행이 없어도 wheel 그룹/권한 조합이 가이드 권장과 다르면 수동 확인 필요
if [[ "$others_exec" -eq 1 ]]; then
  status="취약"
  current_state="su 제한 미적용(일반 사용자 실행 가능). su=${SU_BIN}, perm=${su_perm}, group=${su_group}, pam_wheel=미적용"
else
  status="수동 확인 필요"
  current_state="su 제한 설정 불명확(PAM 미적용 + 권장 권한/그룹 아님). su=${SU_BIN}, perm=${su_perm}, group=${su_group}, wheel_exists=${wheel_exists}"
fi

printf "%s\n%s\n" "$status" "$current_state"
