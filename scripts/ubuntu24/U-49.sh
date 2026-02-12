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

  command -v apt-cache >/dev/null 2>&1 || return
