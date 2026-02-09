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

status="양호"
current_state="불필요한 RPC 서비스 비활성화로 판단"

# KISA 가이드 명시 불필요한 RPC 서비스 목록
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
# 1) systemd 기반 활성 서비스 점검
# --------------------------------------------------
if command -v systemctl >/dev/null 2>&1; then
  checked_any=true
  for n in "${rpc_names[@]}"; do
    # 다양한 서비스명 형식 확인
    # rpc.statd → rpc.statd.service, rpc-statd.service
    service_variants=("${n}.service" "${n//./-}.service")
    
    for svc in "${service_variants[@]}"; do
      if systemctl is-active --quiet "$svc" 2>/dev/null; then
        vuln_reasons+=("systemd:${svc} 실행중")
        break
      fi
    done
  done
fi

# --------------------------------------------------
# 2) 프로세스 기반 점검 (grep 자기 자신 제외)
# --------------------------------------------------
if command -v ps >/dev/null 2>&1; then
  checked_any=true
  
  # 모든 프로세스 목록을 한 번만 가져옴
  ps_output=$(ps -eo comm,args 2>/dev/null)
  
  for n in "${rpc_names[@]}"; do
    # grep -v grep으로 grep 자신 제외
    # comm 또는 args에서 정확한 매칭
    if echo "$ps_output" | grep -v grep | grep -qE "(^|/)${n}(\$|[[:space:]])"; then
      vuln_reasons+=("process:${n} 실행중")
    fi
  done
fi

# --------------------------------------------------
# 3) inetd.conf 기반 점검
# --------------------------------------------------
if [[ -f "$inetd_conf" ]]; then
  checked_any=true
  
  # 주석 제외한 실제 설정만 추출
  active_lines=$(grep -Ev '^[[:space:]]*#' "$inetd_conf" 2>/dev/null)
  
  for n in "${rpc_names[@]}"; do
    # 서비스명이 활성 라인에 포함되어 있는지 확인
    # 형식: <service_name> <socket_type> <protocol> ...
    if echo "$active_lines" | grep -qE "^[[:space:]]*${n}[[:space:]]"; then
      vuln_reasons+=("inetd:${n} 활성")
    fi
  done
fi

# --------------------------------------------------
# 4) xinetd 기반 점검
# --------------------------------------------------
if [[ -d "$xinetd_dir" ]]; then
  checked_any=true
  
  for n in "${rpc_names[@]}"; do
    f="${xinetd_dir}/${n}"
    
    if [[ -f "$f" ]]; then
      # 주석 제외한 실제 설정 추출
      active_config=$(grep -Ev '^[[:space:]]*#' "$f" 2>/dev/null)
      
      # 설정이 비어있으면 skip (주석만 있는 경우)
      if [[ -z "$active_config" ]]; then
        continue
      fi
      
      # disable = yes 체크
      if echo "$active_config" | grep -Eiq '^[[:space:]]*disable[[:space:]]*=[[:space:]]*yes'; then
        # 명시적으로 비활성화됨 - 양호
        continue
      else
        # disable = no 이거나 disable 항목 없음 - 취약
        vuln_reasons+=("xinetd:${n} 활성(disable≠yes)")
      fi
    fi
  done
fi

# --------------------------------------------------
# 5) rpcinfo로 실제 RPC 서비스 확인 (추가 검증)
# --------------------------------------------------
if command -v rpcinfo >/dev/null 2>&1; then
  checked_any=true
  
  # rpcinfo -p로 등록된 RPC 서비스 목록 확인
  rpc_list=$(rpcinfo -p 2>/dev/null | awk '{print $5}' | sort -u)
  
  for n in "${rpc_names[@]}"; do
    # rpc.statd → statd 형태로도 매칭
    service_base="${n#rpc.}"
    
    if echo "$rpc_list" | grep -qE "^${n}$|^${service_base}$"; then
      # 이미 다른 방법으로 탐지되었는지 확인
      if ! printf "%s\n" "${vuln_reasons[@]}" | grep -q "${n}"; then
        vuln_reasons+=("rpcinfo:${n} 등록됨")
      fi
    fi
  done
fi

# --------------------------------------------------
# 6) 최종 판정
# --------------------------------------------------
if [[ "$checked_any" == false ]]; then
  status="수동 확인 필요"
  current_state="점검 도구 없음(systemctl/ps/inetd/xinetd 모두 사용 불가)"
elif (( ${#vuln_reasons[@]} > 0 )); then
  status="취약"
  current_state=$(IFS='; '; echo "${vuln_reasons[*]}")
fi

printf "%s\n%s\n" "$status" "$current_state"