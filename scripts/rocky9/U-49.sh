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

used_any=false
check_failed=false
ver_info=""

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

# --------------------------------------------------
# 1) DNS(named) 서비스 사용 여부 확인
# --------------------------------------------------
if is_active "named.service" || is_enabled "named.service"; then
  used_any=true
fi

# --------------------------------------------------
# 2) 버전 확인(named -v) 및 패치관리 여부 판정
# --------------------------------------------------
if [[ "$used_any" == false ]]; then
  status="양호"
  current_state="DNS(named) 서비스 미사용(active/enabled 아님)"
else
  # named 바이너리로 버전 확인(가능하면)
  if command -v named >/dev/null 2>&1; then
    ver_info="$(named -v 2>/dev/null | head -n 1 | tr -s ' ')"
  else
    check_failed=true
  fi

  # U-49는 "주기적 패치 관리 여부"가 핵심이라 자동 확정 불가 → 수동 확인 필요
  if [[ "$check_failed" == true ]]; then
    status="점검 불가"
    current_state="named 서비스 active/enabled이나 named -v 확인 불가"
  else
    status="수동 확인 필요"
    current_state="DNS(named) 사용(활성/자동시작): 버전=${ver_info:-unknown}; 주기적 패치 관리(정책/주기) 여부 확인 필요"
  fi
fi

printf "%s\n%s\n" "$status" "$current_state"
