#!/bin/bash

################################################################################
# KISA 취약점 분석: U-34
# 항목명: Finger 서비스 비활성화
# Rocky Linux 9 최적화 버전
#
# 판단 기준:
#   양호: Finger 서비스 비활성화 및 포트 미리스닝
#   취약: Finger 서비스 활성화 또는 79번 포트 리스닝
# 위험도: 상
################################################################################

status="양호"
current_state="Finger 서비스 비활성화 상태"

reasons=()

# --------------------------------------------------
# 1) systemd 기반 점검
# --------------------------------------------------
if command -v systemctl >/dev/null 2>&1; then
  for unit in finger.service finger.socket; do
    if systemctl is-active --quiet "$unit" 2>/dev/null; then
      reasons+=("${unit} active")
    fi
    if systemctl is-enabled --quiet "$unit" 2>/dev/null; then
      reasons+=("${unit} enabled")
    fi
  done
fi

# --------------------------------------------------
# 2) 포트 리스닝 점검 (핵심)
# --------------------------------------------------
if command -v ss >/dev/null 2>&1; then
  if ss -lntup 2>/dev/null | grep -Eq ':79\b'; then
    reasons+=("포트 79 리스닝 중 (Finger 서비스)")
  fi
fi

# --------------------------------------------------
# 3) 프로세스 기반 보조 점검
# --------------------------------------------------
if ps -ef 2>/dev/null | grep -E '[f]ingerd' >/dev/null; then
  reasons+=("fingerd 프로세스 실행 중")
fi

# --------------------------------------------------
# 4) xinetd 존재 시 보조 점검
# --------------------------------------------------
xinetd_finger="/etc/xinetd.d/finger"

if [[ -f "$xinetd_finger" ]]; then
  disable_val="$(
    awk -F= '
      /^[[:space:]]*#/ {next}
      {
        gsub(/[[:space:]]+/, "", $0)
        if (tolower($1)=="disable") { val=tolower($2) }
      }
      END { if (val!="") print val }
    ' "$xinetd_finger"
  )"

  if [[ "$disable_val" == "no" ]]; then
    reasons+=("${xinetd_finger}에서 disable=no (활성)")
  fi
fi
# 4-1) inetd 기반 보조 점검 (Ubuntu에서 중요)
inetd_conf="/etc/inetd.conf"
inetd_conf_d="/etc/inetd.conf.d"

if [[ -f "$inetd_conf" ]]; then
  if grep -Eiv '^[[:space:]]*#' "$inetd_conf" | grep -qE '^[[:space:]]*finger[[:space:]]'; then
    reasons+=("${inetd_conf}에서 finger 활성(주석 아님)")
  fi
fi

if [[ -d "$inetd_conf_d" ]]; then
  if grep -RhvE '^[[:space:]]*#' "$inetd_conf_d" 2>/dev/null | grep -qE '^[[:space:]]*finger[[:space:]]'; then
    reasons+=("${inetd_conf_d}/*에서 finger 활성(주석 아님)")
  fi
fi

# --------------------------------------------------
# 5) 최종 판정
# --------------------------------------------------
if (( ${#reasons[@]} > 0 )); then
  status="취약"
  current_state="$(printf '%s; ' "${reasons[@]}")"
  current_state="${current_state%; }"
fi

printf "%s\n%s\n" "$status" "$current_state"
