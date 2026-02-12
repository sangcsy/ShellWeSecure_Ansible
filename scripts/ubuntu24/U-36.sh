#!/bin/bash

################################################################################
# KISA 취약점 분석: U-36
# 항목명: r 계열 서비스 비활성화
# 점검 내용: rlogin, rsh, rexec 서비스의 비활성화 여부 점검
# 판단 기준:
#   양호: r 계열 서비스가 비활성화된 경우
#   취약: r 계열 서비스가 활성화된 경우
# 위험도: 상
################################################################################

status="양호"
current_state="r 계열 서비스 비활성화로 판단"

inetd_conf="/etc/inetd.conf"
xinetd_dir="/etc/xinetd.d"

# --------------------------------------------------
# 1) systemd 기반(rlogin/rsh/rexec) 서비스 활성 여부 점검
# --------------------------------------------------
if command -v systemctl >/dev/null 2>&1; then
  for s in rlogin rsh rexec rlogin-server rsh-server rexec-server; do
    if systemctl list-unit-files --type=service 2>/dev/null | grep -q "^${s}\.service"; then
        if systemctl is-active --quiet "${s}.service" 2>/dev/null; then
        status="취약"
        current_state="systemd ${s}.service 활성 상태"
        fi
        if systemctl is-active --quiet "${s}.socket" 2>/dev/null; then
        status="취약"
        current_state="systemd ${s}.socket 활성 상태"
        fi
        if systemctl is-enabled --quiet "${s}.service"; then
            status="취약"
            current_state="systemd ${s}.service enabled 상태"
        fi
    fi
  done
fi

# --------------------------------------------------
# 2) inetd 기반 점검 (주석 제외)
# --------------------------------------------------
# /etc/inetd.conf에서 주석/공백 라인 제외 후 login/shell/exec 항목이 있으면 취약
if [[ -f "$inetd_conf" ]]; then
  if grep -Eiv '^[[:space:]]*#' "$inetd_conf" 2>/dev/null | \
     grep -Eiq '^[[:space:]]*(login|shell|exec)[[:space:]]'; then
    status="취약"
    current_state="${inetd_conf}에 r 계열 서비스 활성 항목(login/shell/exec) 존재"
  fi
fi

# --------------------------------------------------
# 3) xinetd 기반 점검 (주석 제외)
# --------------------------------------------------
# rlogin/rsh/rexec 설정 파일에서 주석 제외 후 disable=yes가 아니면 취약
if [[ -d "$xinetd_dir" ]]; then
  for f in "${xinetd_dir}/rlogin" "${xinetd_dir}/rsh" "${xinetd_dir}/rexec"; do
    if [[ -f "$f" ]]; then
      if ! grep -Eiv '^[[:space:]]*#' "$f" 2>/dev/null | \
           grep -Eiq '^[[:space:]]*disable[[:space:]]*=[[:space:]]*yes[[:space:]]*$'; then
        status="취약"
        current_state="${f}에서 r 계열 서비스 비활성화(disable=yes) 아님"
      fi
    fi
  done
fi

printf "%s\n%s\n" "$status" "$current_state"
