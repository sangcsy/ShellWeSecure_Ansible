#!/bin/bash

################################################################################
# KISA 취약점 분석: U-42
# 항목명: 불필요한 RPC 서비스 비활성화
# 점검 내용: 불필요한 RPC 서비스의 실행 여부 점검
# 판단 기준:
#   양호: 불필요한 RPC 서비스가 비활성화된 경우
#   취약: 불필요한 RPC 서비스가 활성화된 경우
# 위험도: 상
################################################################################

# 출력 규칙:
# 1번째 줄: STATUS (양호|취약|수동 확인 필요|점검 불가)
# 2번째 줄: CURRENT_STATE (요약 문자열)

status="양호"
current_state="불필요한 RPC 서비스 비활성화로 판단"

# KISA 참고 목록(가이드 명시) 기반 서비스/데몬명
rpc_names=(
  "rpc.cmsd" "rpc.ttdbserverd" "sadmind" "rusersd" "walld" "sprayd"
  "rstatd" "rpc.nisd" "rexd" "rpc.pcnfsd" "rpc.statd" "rpc.ypupdated"
  "rpc.rquotad" "kcms_server" "cachefsd"
)

vuln_reasons=()
checked_any=false

inetd_conf="/etc/inetd.conf"
xinetd_dir="/etc/xinetd.d"

# --------------------------------------------------
# 1) systemd 기반 활성 여부 점검
# --------------------------------------------------
if command -v systemctl >/dev/null 2>&1; then
  checked_any=true
  for n in "${rpc_names[@]}"; do
    if systemctl is-active --quiet "${n}.service" 2>/dev/null; then
      vuln_reasons+=("systemd ${n}.service active")
    fi
  done
fi

# --------------------------------------------------
# 2) 프로세스 기반 점검
# --------------------------------------------------
if command -v ps >/dev/null 2>&1; then
  checked_any=true
  for n in "${rpc_names[@]}"; do
    if ps -ef 2>/dev/null | grep -E "[/ ]${n}([[:space:]]|$)" >/dev/null 2>&1; then
      vuln_reasons+=("process ${n} running")
    fi
  done
fi

# --------------------------------------------------
# 3) inetd 기반 점검 (주석 제외)
# --------------------------------------------------
if [[ -f "$inetd_conf" ]]; then
  checked_any=true
  for n in "${rpc_names[@]}"; do
    if grep -Eiv '^[[:space:]]*#' "$inetd_conf" 2>/dev/null | grep -qi "$n"; then
      vuln_reasons+=("${inetd_conf}에 ${n} 활성 항목 존재")
    fi
  done
fi

# --------------------------------------------------
# 4) xinetd 기반 점검 (주석 제외 처리 적용 ★)
# --------------------------------------------------
if [[ -d "$xinetd_dir" ]]; then
  checked_any=true
  for n in "${rpc_names[@]}"; do
    f="${xinetd_dir}/${n}"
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
# 5) 최종 판정
# --------------------------------------------------
if [[ "$checked_any" == false ]]; then
  status="수동 확인 필요"
  current_state="systemctl/ps/inetd/xinetd 점검 불가(환경 확인 필요)"
elif (( ${#vuln_reasons[@]} > 0 )); then
  status="취약"
  current_state="$(printf "%s; " "${vuln_reasons[@]}")"
fi

printf "%s\n%s\n" "$status" "$current_state"