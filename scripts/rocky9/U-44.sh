#!/bin/bash

################################################################################
# KISA 취약점 분석: U-44
# 항목명: tftp, talk 서비스 비활성화
# 점검 내용: tftp, talk, ntalk 서비스의 활성화 여부 점검
# 판단 기준:
#   양호: tftp, talk, ntalk 서비스가 비활성화된 경우
#   취약: tftp, talk, ntalk 서비스가 활성화된 경우
# 위험도: 상
################################################################################

status="양호"
current_state="tftp/talk/ntalk 서비스 비활성화로 판단"

services=(tftp talk ntalk)
vuln_reasons=()
checked_any=false

inetd_conf="/etc/inetd.conf"
xinetd_dir="/etc/xinetd.d"

# --------------------------------------------------
# 1) systemd 기반 점검 (Rocky9 기준)
# --------------------------------------------------
if command -v systemctl >/dev/null 2>&1; then
  checked_any=true
  for s in "${services[@]}"; do
    if systemctl is-active --quiet "${s}.service" 2>/dev/null; then
      vuln_reasons+=("systemd ${s}.service active")
    fi
    if systemctl is-active --quiet "${s}.socket" 2>/dev/null; then
      vuln_reasons+=("systemd ${s}.socket active")
    fi
  done

  # tftp-server 별칭 보조 점검
  if systemctl is-active --quiet tftp-server.service 2>/dev/null; then
    vuln_reasons+=("systemd tftp-server.service active")
  fi
  if systemctl is-active --quiet tftp-server.socket 2>/dev/null; then
    vuln_reasons+=("systemd tftp-server.socket active")
  fi
fi

# --------------------------------------------------
# 2) inetd 기반 점검 (주석 제외)
# --------------------------------------------------
if [[ -f "$inetd_conf" ]]; then
  checked_any=true
  for s in "${services[@]}"; do
    if grep -Eiv '^[[:space:]]*#' "$inetd_conf" 2>/dev/null | \
       grep -Eiq "^[[:space:]]*${s}[[:space:]]"; then
      vuln_reasons+=("${inetd_conf}에 ${s} 서비스 활성 항목 존재")
    fi
  done
fi

# --------------------------------------------------
# 3) xinetd 기반 점검 (주석 제외 처리 적용)
# --------------------------------------------------
if [[ -d "$xinetd_dir" ]]; then
  checked_any=true
  for s in "${services[@]}"; do
    f="${xinetd_dir}/${s}"
    if [[ -f "$f" ]]; then
      # 주석 제외 후 disable=yes 여부 확인
      if ! grep -Eiv '^[[:space:]]*#' "$f" 2>/dev/null | \
           grep -Eiq '^[[:space:]]*disable[[:space:]]*=[[:space:]]*yes[[:space:]]*$'; then
        vuln_reasons+=("${f}에서 disable=yes 아님")
      fi
    fi
  done
fi

# --------------------------------------------------
# 4) 최종 판정
# --------------------------------------------------
if [[ "$checked_any" == false ]]; then
  status="수동 확인 필요"
  current_state="systemctl/inetd/xinetd 점검 불가(환경 확인 필요)"
elif (( ${#vuln_reasons[@]} > 0 )); then
  status="취약"
  current_state="$(printf "%s; " "${vuln_reasons[@]}")"
fi

printf "%s\n%s\n" "$status" "$current_state"