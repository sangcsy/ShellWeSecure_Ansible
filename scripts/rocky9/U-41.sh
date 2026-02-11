#!/bin/bash

################################################################################
# KISA 취약점 분석: U-41
# 항목명: 불필요한 automountd 제거
# 점검 내용: automountd(autofs) 서비스의 불필요한 사용 여부 점검
# 판단 기준:
#   양호: automountd(autofs) 서비스가 비활성화(또는 미설치)된 경우
#   취약: automountd(autofs) 서비스가 활성화(또는 자동 시작 설정)된 경우
################################################################################

status="양호"
current_state=""

# --------------------------------------------------
# 1) 서비스 활성화 여부 확인 (우선순위 높음)
# --------------------------------------------------
service_running=false
service_enabled=false
found_service=""

if command -v systemctl >/dev/null 2>&1; then
  # autofs 및 automount 서비스명 모두 확인
  for svc in autofs automount; do
    # 실행 중인지 확인
    if systemctl is-active --quiet "${svc}.service" 2>/dev/null; then
      service_running=true
      found_service="${svc}.service"
      break
    fi
    
    # 자동시작 설정되어 있는지 확인
    if systemctl is-enabled --quiet "${svc}.service" 2>/dev/null; then
      service_enabled=true
      found_service="${svc}.service"
      break
    fi
  done
fi

# systemctl 없는 경우 프로세스 확인
if [[ "$service_running" == false ]] && ! command -v systemctl >/dev/null 2>&1; then
  # automount 관련 프로세스 확인 (grep 자기 자신 제외)
  auto_procs=$(ps -eo comm,args 2>/dev/null | grep -v grep | grep -E 'automount|autofs' | wc -l)
  if (( auto_procs > 0 )); then
    service_running=true
    found_service="automount process"
  fi
fi

# --------------------------------------------------
# 2) 최종 판정
# --------------------------------------------------
# 서비스가 실행 중이면 취약
if [[ "$service_running" == true ]]; then
  status="취약"
  current_state="automountd 서비스 실행 중 (${found_service})"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# 자동시작이 설정되어 있으면 취약
if [[ "$service_enabled" == true ]]; then
  status="취약"
  current_state="automountd 자동시작 설정됨 (${found_service})"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# --------------------------------------------------
# 3) 패키지 설치 여부 확인 (참고 정보)
# --------------------------------------------------
package_installed=false

if command -v rpm >/dev/null 2>&1; then
  if rpm -q autofs >/dev/null 2>&1; then
    package_installed=true
  fi
elif command -v dpkg >/dev/null 2>&1; then
  if dpkg -l autofs 2>/dev/null | grep -q '^ii'; then
    package_installed=true
  fi
fi

# --------------------------------------------------
# 4) 양호 판정 (서비스 비활성화 상태)
# --------------------------------------------------
if [[ "$package_installed" == true ]]; then
  status="양호"
  current_state="autofs 설치되어 있으나 서비스 비활성화됨"
else
  status="양호"
  current_state="autofs 미설치"
fi

printf "%s\n%s\n" "$status" "$current_state"