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

# 서비스명과 프로세스명 매핑
declare -A service_map=(
  # tftp 관련
  ["tftp"]="in.tftpd|tftpd|atftpd"
  ["tftp-server"]="in.tftpd|tftpd"
  ["atftp"]="atftpd"
  
  # talk 관련
  ["talk"]="in.talkd|talkd"
  ["ntalk"]="in.ntalkd|ntalkd"
)

vuln_reasons=()
checked_any=false

inetd_conf="/etc/inetd.conf"
xinetd_dir="/etc/xinetd.d"

# --------------------------------------------------
# 1) systemd 기반 점검
# --------------------------------------------------
if command -v systemctl >/dev/null 2>&1; then
  checked_any=true
  
  for svc_name in "${!service_map[@]}"; do
    # .service 파일 확인
    if systemctl is-active --quiet "${svc_name}.service" 2>/dev/null; then
      vuln_reasons+=("systemd:${svc_name}.service 실행중")
    fi
    
    # .socket 파일 확인 (on-demand 활성화)
    if systemctl is-active --quiet "${svc_name}.socket" 2>/dev/null; then
      vuln_reasons+=("systemd:${svc_name}.socket 활성")
    fi
    
    # enabled 상태 확인 (현재 실행 안 되지만 부팅 시 자동 시작)
    if systemctl is-enabled --quiet "${svc_name}.service" 2>/dev/null; then
      # 이미 실행중으로 탐지되지 않았으면 추가
      if ! printf "%s\n" "${vuln_reasons[@]}" | grep -q "${svc_name}.service"; then
        vuln_reasons+=("systemd:${svc_name}.service enabled(부팅시자동시작)")
      fi
    fi
  done
fi

# --------------------------------------------------
# 2) 프로세스 기반 점검
# --------------------------------------------------
if command -v ps >/dev/null 2>&1; then
  checked_any=true
  ps_output=$(ps -eo comm,args 2>/dev/null)
  
  for svc_name in "${!service_map[@]}"; do
    proc_pattern="${service_map[$svc_name]}"
    
    # grep 자신 제외하고 프로세스 검색
    if echo "$ps_output" | grep -v grep | grep -qE "(^|/)($proc_pattern)(\$|[[:space:]])"; then
      # 이미 systemd로 탐지되지 않았으면 추가
      if ! printf "%s\n" "${vuln_reasons[@]}" | grep -q "${svc_name}"; then
        vuln_reasons+=("process:${svc_name} 실행중")
      fi
    fi
  done
fi

# --------------------------------------------------
# 3) inetd 기반 점검
# --------------------------------------------------
if [[ -f "$inetd_conf" ]]; then
  checked_any=true
  
  # 주석 제외한 실제 설정만 추출
  active_lines=$(grep -Ev '^[[:space:]]*#' "$inetd_conf" 2>/dev/null)
  
  # tftp, talk, ntalk 서비스 검색
  for keyword in tftp talk ntalk; do
    if echo "$active_lines" | grep -qE "^[[:space:]]*${keyword}[[:space:]]"; then
      vuln_reasons+=("inetd:${keyword} 활성")
    fi
  done
fi

# --------------------------------------------------
# 4) xinetd 기반 점검
# --------------------------------------------------
if [[ -d "$xinetd_dir" ]]; then
  checked_any=true
  
  # tftp, talk, ntalk 관련 파일들 검색
  for keyword in tftp talk ntalk atftp; do
    f="${xinetd_dir}/${keyword}"
    
    if [[ -f "$f" ]]; then
      # 주석 제외한 실제 설정 추출
      active_config=$(grep -Ev '^[[:space:]]*#' "$f" 2>/dev/null)
      
      # 설정이 비어있으면 skip (주석만 있는 경우)
      if [[ -z "$active_config" ]]; then
        continue
      fi
      
      # disable = yes 확인
      if echo "$active_config" | grep -Eiq '^[[:space:]]*disable[[:space:]]*=[[:space:]]*yes'; then
        # 명시적으로 비활성화됨 - 양호
        continue
      else
        # disable = no 이거나 disable 항목 없음 - 취약
        vuln_reasons+=("xinetd:${keyword} 활성(disable≠yes)")
      fi
    fi
  done
fi

# --------------------------------------------------
# 5) 포트 리스닝 확인 (추가 검증)
# --------------------------------------------------
if command -v ss >/dev/null 2>&1 || command -v netstat >/dev/null 2>&1; then
  checked_any=true
  
  # tftp: UDP 69
  # talk: UDP 517
  # ntalk: UDP 518
  
  if command -v ss >/dev/null 2>&1; then
    listening_ports=$(ss -ulpn 2>/dev/null | awk '{print $5}')
  else
    listening_ports=$(netstat -ulpn 2>/dev/null | awk '{print $4}')
  fi
  
  # tftp 포트 확인
  if echo "$listening_ports" | grep -qE ':69$|\.69$'; then
    if ! printf "%s\n" "${vuln_reasons[@]}" | grep -q "tftp"; then
      vuln_reasons+=("network:tftp포트(69) 리스닝")
    fi
  fi
  
  # talk 포트 확인
  if echo "$listening_ports" | grep -qE ':517$|\.517$'; then
    if ! printf "%s\n" "${vuln_reasons[@]}" | grep -q "talk"; then
      vuln_reasons+=("network:talk포트(517) 리스닝")
    fi
  fi
  
  # ntalk 포트 확인
  if echo "$listening_ports" | grep -qE ':518$|\.518$'; then
    if ! printf "%s\n" "${vuln_reasons[@]}" | grep -q "ntalk"; then
      vuln_reasons+=("network:ntalk포트(518) 리스닝")
    fi
  fi
fi

# --------------------------------------------------
# 6) 최종 판정
# --------------------------------------------------
if [[ "$checked_any" == false ]]; then
  status="수동 확인 필요"
  current_state="점검 도구 없음(systemctl/ps/inetd/xinetd/ss/netstat 모두 사용 불가)"
elif (( ${#vuln_reasons[@]} > 0 )); then
  status="취약"
  current_state=$(IFS='; '; echo "${vuln_reasons[*]}")
fi

printf "%s\n%s\n" "$status" "$current_state"