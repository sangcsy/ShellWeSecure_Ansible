#!/bin/bash

################################################################################
# KISA 취약점 분석: U-58 (Ubuntu 24 전용)
# 항목명: 불필요한 SNMP 서비스 구동 점검
# 점검 내용: SNMP 서비스 활성화 여부 점검
# 판단 기준:
#   양호: SNMP 서비스를 사용하지 않는 경우
#   취약: SNMP 서비스를 사용하는 경우
# 위험도: 중
################################################################################

# 출력 규칙:
# 1행: STATUS (양호|취약|수동 확인 필요|점검 불가)
# 2행: CURRENT_STATE (요약 문자열)

status="양호"
current_state="SNMP 서비스 미사용 (N/A)"

service_unit="snmpd.service"
reasons=()

# -----------------------------
# 0. systemctl 존재 여부 확인
# -----------------------------
if ! command -v systemctl >/dev/null 2>&1; then
  status="점검 불가"
  current_state="systemctl 명령어 없음(systemd 미사용 환경)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# -----------------------------
# (Ubuntu) 패키지 설치 여부 확인 유틸 (참고 정보용)
# -----------------------------
is_pkg_installed() {
  local p="$1"
  command -v dpkg-query >/dev/null 2>&1 || return 1
  dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q "install ok installed"
}

# -----------------------------
# 1. 서비스 유닛 존재 여부 확인
# -----------------------------
unit_exists=false
if systemctl list-unit-files --type=service 2>/dev/null | awk '{print $1}' | grep -qx "$service_unit"; then
  unit_exists=true
fi

if [[ "$unit_exists" != true ]]; then
  # Ubuntu에선 패키지명: snmpd / snmp
  if is_pkg_installed "snmpd" || is_pkg_installed "snmp"; then
    status="양호"
    current_state="SNMP 패키지(snmpd/snmp)는 설치되어 있으나 ${service_unit} 유닛 미존재(서비스 미사용)"
  else
    status="양호"
    current_state="SNMP 패키지(snmpd/snmp) 미설치 및 ${service_unit} 유닛 미존재"
  fi
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# -----------------------------
# 2. Active 상태 확인
# -----------------------------
svc_active=false
if systemctl is-active --quiet "$service_unit" 2>/dev/null; then
  svc_active=true
  reasons+=("현재 실행 중(Active)")
fi

# -----------------------------
# 3. Enabled/Masked 등 부팅 자동실행 상태 확인
# -----------------------------
enabled_state="$(systemctl is-enabled "$service_unit" 2>/dev/null || true)"

svc_enabled=false
svc_masked=false

if [[ "$enabled_state" == "enabled" ]]; then
  svc_enabled=true
  reasons+=("자동 실행 설정됨(Enabled)")
elif [[ "$enabled_state" == "masked" ]]; then
  svc_masked=true
  reasons+=("마스킹됨(Masked)")
elif [[ -n "$enabled_state" ]]; then
  reasons+=("부팅설정 상태=${enabled_state}")
else
  reasons+=("부팅설정 상태 확인불가")
fi

# -----------------------------
# 4. 결과 판정
# -----------------------------
if [[ "$svc_active" == true || "$svc_enabled" == true ]]; then
  status="취약"
  msg="$(printf "%s, " "${reasons[@]}")"
  msg="${msg%, }"
  current_state="SNMP 서비스(${service_unit}) 사용 중: ${msg}"
else
  status="양호"
  msg="$(printf "%s, " "${reasons[@]}")"
  msg="${msg%, }"
  current_state="SNMP 서비스(${service_unit}) 비활성 상태: ${msg}"
fi

printf "%s\n%s\n" "$status" "$current_state"
exit 0
