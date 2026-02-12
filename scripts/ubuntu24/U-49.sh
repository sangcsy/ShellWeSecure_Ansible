#!/bin/bash

################################################################################
# KISA 취약점 분석: U-49 (Ubuntu 24 전용)
# 항목명: DNS 보안 버전 패치
# 점검 내용: BIND 최신 버전 사용 유무 및 주기적 보안 패치 여부 점검
# 판단 기준:
#   양호: 주기적으로 패치를 관리하는 경우
#   취약: 주기적으로 패치를 관리하고 있지 않은 경우
# 위험도: 상
################################################################################

status="양호"
current_state="DNS(BIND) 서비스 미사용(N/A)"

# --------------------------------------------------
# systemd active/enabled
# --------------------------------------------------
is_active() {
  command -v systemctl >/dev/null 2>&1 || return 1
  systemctl is-active --quiet "$1" 2>/dev/null
}

is_enabled() {
  command -v systemctl >/dev/null 2>&1 || return 1
  systemctl is-enabled --quiet "$1" 2>/dev/null
}

# --------------------------------------------------
# Ubuntu: 업데이트 필요 여부(apt-cache policy)
# 반환:
#   0: update available
#   1: no update
#   2: unknown
# --------------------------------------------------
check_update_available_apt() {
  local p="$1"
  local installed candidate

  command -v apt-cache >/dev/null 2>&1 || return 2

  installed="$(apt-cache policy "$p" 2>/dev/null | awk -F': ' '/Installed:/ {print $2; exit}')"
  candidate="$(apt-cache policy "$p" 2>/dev/null | awk -F': ' '/Candidate:/ {print $2; exit}')"

  [[ -z "$installed" || -z "$candidate" ]] && return 2
  [[ "$installed" == "(none)" || "$candidate" == "(none)" ]] && return 2

  if [[ "$installed" != "$candidate" ]]; then
    return 0
  fi
  return 1
}

# -----------------------------
# 1) DNS(BIND) 사용 여부
# -----------------------------
used_any=false
if is_active "named.service" || is_enabled "named.service" || \
   is_active "bind9.service" || is_enabled "bind9.service"; then
  used_any=true
fi

if [[ "$used_any" != true ]]; then
  status="양호"
  current_state="DNS(BIND) 서비스 미사용(active/enabled 아님)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# -----------------------------
# 2) 버전 확인
# -----------------------------
ver_info="unknown"
if command -v named >/dev/null 2>&1; then
  ver_info="$(named -v 2>/dev/null | head -n 1 | tr -s ' ')"
elif dpkg -s bind9 >/dev/null 2>&1; then
  ver_info="bind9 $(dpkg-query -W -f='${Version}' bind9 2>/dev/null)"
else
  status="점검 불가"
  current_state="BIND 서비스 active/enabled이나 버전 확인 명령/패키지 정보 없음"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# -----------------------------
# 3) 업데이트 필요 여부(자동 판정)
# -----------------------------
if check_update_available_apt "bind9"; then
  status="취약"
  current_state="DNS(BIND) 사용: 버전=${ver_info}; bind9 업데이트 필요(Installed != Candidate)"
else
  rc=$?
  if [[ "$rc" -eq 1 ]]; then
    status="양호"
    current_state="DNS(BIND) 사용: 버전=${ver_info}; bind9 업데이트 필요 없음"
  else
    status="수동 확인 필요"
    current_state="DNS(BIND) 사용: 버전=${ver_info}; repo/패키지 상태로 최신 여부 자동판단 불가"
  fi
fi

printf "%s\n%s\n" "$status" "$current_state"
