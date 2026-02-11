#!/bin/bash

################################################################################
# KISA 취약점 분석: U-52 (Rocky 9)
# 항목명: Telnet 서비스 비활성화
# 점검 내용: 원격 접속 시 Telnet 프로토콜 사용 여부 점검
# 판단 기준:
#   양호: 원격 접속 시 Telnet 프로토콜을 비활성화하고 있는 경우
#   취약: 원격 접속 시 Telnet 프로토콜을 사용하는 경우
# 위험도: 중
################################################################################

status="양호"
current_state="Telnet 서비스 미설치 (N/A)"

# 내부 변수
is_installed=false
is_running=false
reasons=()

# -----------------------------
# 1. 패키지 설치 여부 확인
# -----------------------------
if rpm -qa | grep -q "telnet-server"; then
  is_installed=true
fi

# -----------------------------
# 2. 서비스 구동 여부 확인 (Systemd - Rocky 9 표준)
#    Rocky 9에서는 주로 telnet.socket으로 동작함
# -----------------------------
check_systemd_service() {
  local svc=$1
  local active_state enabled_state
  
  active_state=$(systemctl is-active "$svc" 2>/dev/null || echo "inactive")
  enabled_state=$(systemctl is-enabled "$svc" 2>/dev/null || echo "disabled")
  
  if [[ "$active_state" == "active" ]]; then
    is_running=true
    reasons+=("Systemd: $svc 실행 중(Active)")
  elif [[ "$enabled_state" =~ ^(enabled|static)$ ]] && [[ "$enabled_state" != "masked" ]]; then
    is_running=true
    reasons+=("Systemd: $svc 자동 실행 설정됨($enabled_state)")
  fi
}

check_systemd_service "telnet.socket"
check_systemd_service "telnet.service"

# -----------------------------
# 3. 서비스 구동 여부 확인 (Xinetd - Legacy)
#    /etc/xinetd.d/telnet 파일이 있고 disable = no 인 경우
# -----------------------------
if [[ -f /etc/xinetd.d/telnet ]]; then
  # 주석 제거 후 disable 설정 확인
  if grep -vE '^[[:space:]]*#' /etc/xinetd.d/telnet | grep -q "disable[[:space:]]*=[[:space:]]*no"; then
    is_running=true
    reasons+=("Xinetd: 설정 파일(/etc/xinetd.d/telnet) 존재 및 활성화됨")
  fi
fi

# -----------------------------
# 4. 서비스 구동 여부 확인 (Inetd - Ancient Legacy)
#    /etc/inetd.conf 파일에 telnet 라인이 주석 해제되어 있는 경우
# -----------------------------
if [[ -f /etc/inetd.conf ]]; then
  # 주석(#)으로 시작하지 않는 줄에서 telnet 서비스 정의가 있는지 확인
  if grep -vE '^[[:space:]]*#' /etc/inetd.conf | grep -qw "telnet"; then
    is_running=true
    reasons+=("Inetd: 설정 파일(/etc/inetd.conf) 존재 및 활성화됨")
  fi
fi

# -----------------------------
# 5. 결과 판정
# -----------------------------

if [[ "$is_running" == true ]]; then
  # 서비스가 돌고 있으면 무조건 취약 (패키지 설치 여부보다 우선)
  status="취약"
  
  # 메시지 조합
  msg=""
  for r in "${reasons[@]}"; do
    msg+="${r}, "
  done
  current_state="Telnet 서비스 구동 중: ${msg%, }"

elif [[ "$is_installed" == true ]]; then
  # 설치는 되어 있으나 실행 중이지 않음 -> 양호 (보안상 삭제 권고를 멘트로 남김)
  status="양호"
  current_state="Telnet 패키지(telnet-server) 설치됨, 구동 서비스 없음(비활성화 상태)"

else
  # 아예 미설치 -> 양호
  status="양호"
  current_state="Telnet 서비스 미설치 및 미구동"
fi

# -----------------------------
# 6. 최종 출력
# -----------------------------
printf "%s\n%s\n" "$status" "$current_state"