#!/bin/bash

################################################################################
# KISA 취약점 분석: U-38
# 항목명: DoS 공격에 취약한 서비스 비활성화
# 점검 내용: DoS 공격에 취약한 서비스(echo, discard, daytime, chargen) 비활성화 여부 점검
# 판단 기준:
#   양호: DoS 공격에 취약한 서비스가 비활성화된 경우
#   취약: DoS 공격에 취약한 서비스가 활성화된 경우
# 위험도: 상
################################################################################

status="양호"
current_state="DoS 취약 서비스(echo/discard/daytime/chargen) 비활성화 상태"

services=(echo discard daytime chargen)
ports=(7 9 13 19)
xinetd_dir="/etc/xinetd.d"

vuln_reasons=()

# --------------------------------------------------
# 1) systemd 서비스/소켓 활성 여부 점검
# --------------------------------------------------
if command -v systemctl >/dev/null 2>&1; then
  for s in "${services[@]}"; do
    # enabled 여부
    if systemctl list-unit-files --no-legend --no-pager 2>/dev/null \
        | awk '{print $1}' \
        | grep -Eq "^${s}.*\.(service|socket)$"; then

      unit_list=$(systemctl list-unit-files --no-legend --no-pager \
                   | awk '{print $1}' \
                   | grep -E "^${s}.*\.(service|socket)$")

      for u in $unit_list; do
        if systemctl is-enabled --quiet "$u" 2>/dev/null; then
          vuln_reasons+=("systemd ${u} enabled")
        fi

        if systemctl is-active --quiet "$u" 2>/dev/null; then
          vuln_reasons+=("systemd ${u} active")
        fi
      done
    fi
  done
fi

# --------------------------------------------------
# 2) 포트 리스닝 여부 점검 (핵심 점검)
# --------------------------------------------------
if command -v ss >/dev/null 2>&1; then
  for p in "${ports[@]}"; do
    if ss -lntup 2>/dev/null | grep -Eq ":${p}\b"; then
      vuln_reasons+=("포트 ${p} 리스닝 중 (DoS 취약 서비스 가능성)")
    fi
  done
fi

# --------------------------------------------------
# 3) xinetd 설정 파일 존재 시 점검 (보조 점검)
# --------------------------------------------------
if [[ -d "$xinetd_dir" ]]; then
  for s in "${services[@]}"; do
    f="${xinetd_dir}/${s}"
    if [[ -f "$f" ]]; then
      disable_val="$(
        awk -F= '
          /^[[:space:]]*#/ {next}
          {
            gsub(/[[:space:]]+/, "", $0)
            if (tolower($1)=="disable") { val=tolower($2) }
          }
          END { if (val!="") print val }
        ' "$f"
      )"

      if [[ "$disable_val" == "no" ]]; then
        vuln_reasons+=("${f}에서 ${s} 활성(disable=no)")
      fi
    fi
  done
fi

# --------------------------------------------------
# 4) 최종 판정
# --------------------------------------------------
if (( ${#vuln_reasons[@]} > 0 )); then
  status="취약"
  current_state="$(printf "%s; " "${vuln_reasons[@]}")"
  current_state="${current_state%; }"
fi

printf "%s\n%s\n" "$status" "$current_state"
