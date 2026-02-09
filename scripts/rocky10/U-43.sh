#!/bin/bash

################################################################################
# KISA 취약점 분석: U-43
# 항목명: NIS, NIS+ 점검
# 점검 내용: 안전하지 않은 NIS 서비스 비활성화, 불가피 사용 시 NIS+ 사용 여부 점검
# 판단 기준:
#   양호: NIS 서비스가 비활성화되어 있거나, 불가피하게 사용 시 NIS+ 서비스를 사용하는 경우
#   취약: NIS 서비스가 활성화된 경우
# 위험도: 상
################################################################################

status="양호"
current_state="NIS 비활성화로 판단"

# KISA 기준 NIS 관련 서비스/데몬
# systemd 서비스명과 프로세스명 매핑
declare -A nis_services=(
  ["ypserv"]="ypserv"           # NIS 서버
  ["ypbind"]="ypbind"           # NIS 클라이언트
  ["ypxfrd"]="ypxfrd"           # NIS 맵 전송
  ["yppasswdd"]="rpc.yppasswdd" # 비밀번호 변경
  ["ypupdated"]="rpc.ypupdated" # 맵 업데이트
)

# NIS+ 서비스
declare -A nisplus_services=(
  ["rpc-nisd"]="rpc.nisd"       # NIS+ 데몬
)

nis_active=()
nisplus_active=()

# --------------------------------------------------
# 1) systemd 기반 검사
# --------------------------------------------------
if command -v systemctl >/dev/null 2>&1; then
  # NIS 서비스 확인
  for svc_name in "${!nis_services[@]}"; do
    if systemctl is-active --quiet "${svc_name}.service" 2>/dev/null; then
      nis_active+=("systemd:${svc_name}")
    fi
  done
  
  # NIS+ 서비스 확인
  for svc_name in "${!nisplus_services[@]}"; do
    if systemctl is-active --quiet "${svc_name}.service" 2>/dev/null; then
      nisplus_active+=("systemd:${svc_name}")
    fi
  done
fi

# --------------------------------------------------
# 2) 프로세스 기반 검사
# --------------------------------------------------
if command -v ps >/dev/null 2>&1; then
  ps_output=$(ps -eo comm,args 2>/dev/null)
  
  # NIS 프로세스 확인
  for proc_name in "${nis_services[@]}"; do
    if echo "$ps_output" | grep -v grep | grep -qE "(^|/)${proc_name}(\$|[[:space:]])"; then
      # 이미 systemd로 탐지되었는지 확인
      already_detected=false
      for detected in "${nis_active[@]}"; do
        if [[ "$detected" == *"${proc_name}"* ]]; then
          already_detected=true
          break
        fi
      done
      
      if [[ "$already_detected" == false ]]; then
        nis_active+=("process:${proc_name}")
      fi
    fi
  done
  
  # NIS+ 프로세스 확인
  for proc_name in "${nisplus_services[@]}"; do
    if echo "$ps_output" | grep -v grep | grep -qE "(^|/)${proc_name}(\$|[[:space:]])"; then
      already_detected=false
      for detected in "${nisplus_active[@]}"; do
        if [[ "$detected" == *"${proc_name}"* ]]; then
          already_detected=true
          break
        fi
      done
      
      if [[ "$already_detected" == false ]]; then
        nisplus_active+=("process:${proc_name}")
      fi
    fi
  done
fi

# --------------------------------------------------
# 3) ypwhich로 NIS 바인딩 확인 (클라이언트 검증)
# --------------------------------------------------
if command -v ypwhich >/dev/null 2>&1; then
  if ypwhich >/dev/null 2>&1; then
    # NIS 서버에 바인딩되어 있음
    if ! printf "%s\n" "${nis_active[@]}" | grep -q "ypbind"; then
      nis_active+=("ypwhich:NIS서버바인딩됨")
    fi
  fi
fi

# --------------------------------------------------
# 4) /etc/defaultdomain 파일 확인 (NIS 도메인 설정)
# --------------------------------------------------
if [[ -f /etc/defaultdomain ]]; then
  nis_domain=$(cat /etc/defaultdomain 2>/dev/null | tr -d '[:space:]')
  if [[ -n "$nis_domain" ]]; then
    # NIS 도메인이 설정되어 있으면 NIS 사용 가능성 높음
    if (( ${#nis_active[@]} == 0 )); then
      nis_active+=("config:/etc/defaultdomain설정됨(${nis_domain})")
    fi
  fi
fi

# --------------------------------------------------
# 5) 최종 판정
# --------------------------------------------------
if (( ${#nis_active[@]} > 0 )); then
  # NIS 서비스 활성화 → 무조건 취약
  status="취약"
  detail=$(IFS=', '; echo "${nis_active[*]}")
  current_state="NIS 서비스 활성: ${detail}"
  
  # NIS+ 도 같이 실행 중이면 경고 추가
  if (( ${#nisplus_active[@]} > 0 )); then
    nisplus_detail=$(IFS=', '; echo "${nisplus_active[*]}")
    current_state="${current_state}; NIS+도 실행중: ${nisplus_detail} (NIS 완전 제거 필요)"
  fi
  
elif (( ${#nisplus_active[@]} > 0 )); then
  # NIS 없고 NIS+만 사용 → 양호 (불가피한 경우)
  status="양호"
  detail=$(IFS=', '; echo "${nisplus_active[*]}")
  current_state="NIS 비활성 + NIS+ 사용: ${detail}"
  
else
  # NIS/NIS+ 모두 비활성 → 양호
  status="양호"
  current_state="NIS/NIS+ 서비스 미사용"
fi

printf "%s\n%s\n" "$status" "$current_state"