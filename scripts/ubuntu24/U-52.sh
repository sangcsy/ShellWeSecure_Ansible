#!/bin/bash

################################################################################
# KISA 취약점 분석: U-52 (Ubuntu 24 전용) 
# 항목명: Telnet 서비스 비활성화
# 점검 내용: 원격 접속 시 Telnet 프로토콜 사용 여부 점검
# 판단 기준:
#   양호: 원격 접속 시 Telnet 프로토콜을 비활성화하고 있는 경우
#   취약: 원격 접속 시 Telnet 프로토콜을 사용하는 경우
# 위험도: 중
################################################################################

status="양호"
current_state="Telnet 서비스 미설치 (N/A)"

is_installed=false
is_running=false
reasons=()

# -----------------------------
# 1. 패키지 설치 여부 확인 (Ubuntu: dpkg)
#  - Telnet 서버는 보통 telnetd / telnetd-ssl 로 설치됨
#  - inetd/xinetd 기반으로 뜰 수 있어 관련 패키지도 참고
# -----------------------------
is_pkg_installed() {
  local p="$1"
  command -v dpkg-query >/dev/null 2>&1 || return 1
  dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q "install ok installed"
}

for p in telnetd telnetd-ssl inetutils-inetd openbsd-inetd xinetd; do
  if is_pkg_installed "$p"; then
    is_installed=true
    break
  fi
done

# -----------------------------
# 2. 서비스 구동 여부 확인 (Systemd)
#  - 일부 환경에서 telnet.socket/telnet.service로 운영될 수 있음
# -----------------------------
check_systemd_service() {
  local svc=$1
  local active_state enabled_state

  command -v systemctl >/dev/null 2>&1 || return 0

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
# 3. 서비스 구동 여부 확인 (Xinetd)
# -----------------------------
if [[ -f /etc/xinetd.d/telnet ]]; then
  if grep -vE '^[[:space:]]*#' /etc/xinetd.d/telnet | grep -qE "disable[[:space:]]*=[[:space:]]*no"; then
    is_running=true
    reasons+=("Xinetd: 설정 파일(/etc/xinetd.d/telnet) 존재 및 활성화됨")
  fi
fi

# -----------------------------
# 4. 서비스 구동 여부 확인 (Inetd)
#  - /etc/inetd.conf 또는 /etc/inetd.conf.d/* 에서 telnet 활성 가능
# -----------------------------
if [[ -f /etc/inetd.conf ]]; then
  if grep -vE '^[[:space:]]*#' /etc/inetd.conf | grep -qw "telnet"; then
    is_running=true
    reasons+=("Inetd: 설정 파일(/etc/inetd.conf)에서 telnet 활성")
  fi
fi

# inetd.conf.d 하위에 분리되어 있는 경우도 방어적으로 확인
if [[ -d /etc/inetd.conf.d ]]; then
  if grep -RhvE '^[[:space:]]*#' /etc/inetd.conf.d 2>/dev/null | grep -qw "telnet"; then
    is_running=true
    reasons+=("Inetd: /etc/inetd.conf.d/* 에서 telnet 활성")
  fi
fi

# -----------------------------
# 5. 결과 판정
# -----------------------------
if [[ "$is_running" == true ]]; then
  status="취약"
  msg=""
  for r in "${reasons[@]}"; do
    msg+="${r}, "
  done
  current_state="Telnet 서비스 구동 중: ${msg%, }"

elif [[ "$is_installed" == true ]]; then
  status="양호"
  current_state="Telnet 관련 패키지 설치됨, 구동 서비스 없음(비활성화 상태)"

else
  status="양호"
  current_state="Telnet 서비스 미설치 및 미구동"
fi

printf "%s\n%s\n" "$status" "$current_state"
