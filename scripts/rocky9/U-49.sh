#!/bin/bash

################################################################################
# KISA 취약점 분석: U-49 (Rocky 9) 
# 항목명: DNS 보안 버전 패치
# 점검 내용: BIND 최신 버전 사용 유무 및 주기적 보안 패치 여부 점검
# 판단 기준:
#   양호: 주기적으로 패치를 관리하는 경우
#   취약: 주기적으로 패치를 관리하고 있지 않은 경우
# 위험도: 상
################################################################################

status="양호"
current_state="DNS(named) 서비스 미사용(N/A)"

# --------------------------------------------------
# Rocky9: active 또는 enabled면 "사용(운영 대상)"으로 판단
# --------------------------------------------------
is_active() {
  command -v systemctl >/dev/null 2>&1 || return 1
  systemctl is-active --quiet "$1" 2>/dev/null
}

is_enabled() {
  command -v systemctl >/dev/null 2>&1 || return 1
  systemctl is-enabled --quiet "$1" 2>/dev/null
}

# -----------------------------
# dnf check-update wrapper
#   RC=0   : no updates
#   RC=100 : updates available
#   else  : unknown/error
# -----------------------------
check_updates_for() {
  local rc
  if command -v dnf >/dev/null 2>&1; then
    dnf -q check-update "$@" >/dev/null 2>&1
    rc=$?
    echo "$rc"
    return 0
  elif command -v yum >/dev/null 2>&1; then
    yum -q check-update "$@" >/dev/null 2>&1
    rc=$?
    echo "$rc"
    return 0
  else
    echo "2"
    return 0
  fi
}

# -----------------------------
# 1) DNS(named) 사용 여부
# -----------------------------
used_any=false
if is_active "named.service" || is_enabled "named.service"; then
  used_any=true
fi

if [[ "$used_any" != true ]]; then
  status="양호"
  current_state="DNS(named) 서비스 미사용(active/enabled 아님)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# -----------------------------
# 2) 버전 확인
# -----------------------------
ver_info="unknown"
if command -v named >/dev/null 2>&1; then
  ver_info="$(named -v 2>/dev/null | head -n 1 | tr -s ' ')"
else
  status="점검 불가"
  current_state="named 서비스 active/enabled이나 named 명령 미존재(패키지/경로 확인 필요)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# -----------------------------
# 3) 업데이트 필요 여부(자동 판정)
#   - bind 관련 패키지들 대상으로 업데이트 유무 확인
# -----------------------------
rc="$(check_updates_for bind bind-libs bind-utils)"

if [[ "$rc" == "100" ]]; then
  status="취약"
  current_state="DNS(named) 사용: 버전=${ver_info}; BIND 업데이트 필요(dnf check-update: updates available)"
elif [[ "$rc" == "0" ]]; then
  status="양호"
  current_state="DNS(named) 사용: 버전=${ver_info}; BIND 업데이트 필요 없음"
else
  status="수동 확인 필요"
  current_state="DNS(named) 사용: 버전=${ver_info}; repo/네트워크 등으로 최신 여부 자동판단 불가(dnf/yum check-update rc=${rc})"
fi

printf "%s\n%s\n" "$status" "$current_state"
