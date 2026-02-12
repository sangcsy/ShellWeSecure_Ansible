#!/bin/bash

################################################################################
# KISA 취약점 분석: U-06 (Ubuntu24 최소 수정 반영)
# 항목명: 사용자 계정 su 기능 제한
# 점검 내용: su 명령어 사용을 특정 그룹에만 허용하도록 제한되어 있는지 점검
#
# Ubuntu 보완:
#  - Ubuntu는 wheel 대신 sudo 그룹을 쓰는 경우가 흔함
#  - PAM에서 pam_wheel.so group=sudo 형태 또는
#    su 바이너리 그룹을 sudo로 두고 4750 등으로 제한하는 방식도 허용
#
# 출력 규칙:
#   1번째 줄: STATUS (양호|취약|수동 확인 필요|점검 불가)
#   2번째 줄: CURRENT_STATE (요약 문자열)
################################################################################

status="수동 확인 필요"
current_state="su 제한 설정 확인"

PAM_SU="/etc/pam.d/su"
GROUP_FILE="/etc/group"

# su 경로: /usr/bin/su 우선, 없으면 /bin/su
SU_BIN="/usr/bin/su"
[[ -f "$SU_BIN" ]] || SU_BIN="/bin/su"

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

# 그룹 존재/멤버 확인 (wheel + sudo)
wheel_exists=0
sudo_exists=0
wheel_members=""
sudo_members=""

if [[ -f "$GROUP_FILE" ]]; then
  if grep -qE '^[[:space:]]*wheel:' "$GROUP_FILE" 2>/dev/null; then
    wheel_exists=1
    wheel_members="$(awk -F: '$1=="wheel"{print $4}' "$GROUP_FILE" 2>/dev/null)"
  fi
  if grep -qE '^[[:space:]]*sudo:' "$GROUP_FILE" 2>/dev/null; then
    sudo_exists=1
    sudo_members="$(awk -F: '$1=="sudo"{print $4}' "$GROUP_FILE" 2>/dev/null)"
  fi
fi

# 1) PAM 기반 제한 확인 (/etc/pam.d/su 의 pam_wheel.so)
pam_wheel_active=0
pam_wheel_line=""
pam_wheel_group=""

if [[ -f "$PAM_SU" ]]; then
  # 주석 제외 + "auth required ... pam_wheel.so" 형태만 인정
  pam_wheel_line="$(
    awk '
      /^[[:space:]]*#/ {next}
      $1=="auth" && $2=="required" && $3 ~ /pam_wheel\.so$/ {print; exit}
    ' "$PAM_SU" 2>/dev/null
  )"

  if [[ -n "$pam_wheel_line" ]]; then
    pam_wheel_active=1
    pam_wheel_group="$(echo "$pam_wheel_line" | grep -oE 'group=[^[:space:]]+' | head -n1 | cut -d= -f2)"
    # group= 미지정이면 배포판에 따라 wheel 또는 root 그룹 기반일 수 있어 wheel로 간주(기존 로직 유지)
    [[ -n "$pam_wheel_group" ]] || pam_wheel_group="wheel"
  fi
fi

# === 판정 로직 ===
# A) PAM 적용 중이면 양호로 판단하되, group이 wheel/sudo인데 실제 그룹이 없으면 수동 확인 필요
if [[ "$pam_wheel_active" -eq 1 ]]; then
  if [[ "$pam_wheel_group" == "wheel" && "$wheel_exists" -eq 0 ]]; then
    status="수동 확인 필요"
    current_state="pam_wheel 적용(pam='${pam_wheel_line}')이나 wheel 그룹 미존재(/etc/group 확인). su_perm=${su_perm}, su_group=${su_group}"
    printf "%s\n%s\n" "$status" "$current_state"
    exit 0
  fi
  if [[ "$pam_wheel_group" == "sudo" && "$sudo_exists" -eq 0 ]]; then
    status="수동 확인 필요"
    current_state="pam_wheel 적용(pam='${pam_wheel_line}')이나 sudo 그룹 미존재(/etc/group 확인). su_perm=${su_perm}, su_group=${su_group}"
    printf "%s\n%s\n" "$status" "$current_state"
    exit 0
  fi

  status="양호"
  current_state="PAM으로 su 제한 적용(pam='${pam_wheel_line}', group=${pam_wheel_group}). su_perm=${su_perm}, su_group=${su_group}"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# B) PAM 미적용인 경우: 권한/그룹으로 제한 확인
# - wheel 또는 sudo 그룹에 su 바이너리가 속하고
# - others 실행 불가 + setuid(root)로 제한된 경우를 양호로 인정
restricted_by_perm=0

# others 실행 비트 확인(마지막 자리)
others_digit="${su_perm: -1}"
others_exec=0
case "$others_digit" in
  1|3|5|7) others_exec=1 ;;
esac

# 제한 그룹 후보 (Ubuntu: sudo / Rocky: wheel)
group_ok=0
group_name=""

if [[ "$wheel_exists" -eq 1 && "$su_group" == "wheel" ]]; then
  group_ok=1
  group_name="wheel"
elif [[ "$sudo_exists" -eq 1 && "$su_group" == "sudo" ]]; then
  group_ok=1
  group_name="sudo"
fi

if [[ "$group_ok" -eq 1 ]]; then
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
  members=""
  if [[ "$group_name" == "wheel" ]]; then
    members="${wheel_members:-없음}"
  else
    members="${sudo_members:-없음}"
  fi
  status="양호"
  current_state="권한/그룹으로 su 제한 적용(su=${SU_BIN}, perm=${su_perm}, group=${su_group}, ${group_name}_members=${members})"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# C) 제한 근거 부족
if [[ "$others_exec" -eq 1 ]]; then
  status="취약"
  current_state="su 제한 미적용(일반 사용자 실행 가능). su=${SU_BIN}, perm=${su_perm}, group=${su_group}, pam_wheel=미적용"
else
  status="수동 확인 필요"
  current_state="su 제한 설정 불명확(PAM 미적용 + 권장 권한/그룹 아님). su=${SU_BIN}, perm=${su_perm}, group=${su_group}, wheel_exists=${wheel_exists}, sudo_exists=${sudo_exists}"
fi

printf "%s\n%s\n" "$status" "$current_state"
