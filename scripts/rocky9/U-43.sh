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

# 기준서 Linux 점검 명시(yp 계열 + rpc.yppasswdd, rpc.ypupdated)
nis_units=("ypserv" "ypbind" "ypxfrd" "rpc.yppasswdd" "rpc.ypupdated")
# NIS+ 대표 데몬(불가피 사용 시)
nisplus_units=("rpc.nisd")

nis_active=()
nisplus_active=()

# Rocky9은 systemd가 기본. 없으면 수동 확인.
if ! command -v systemctl >/dev/null 2>&1; then
  status="수동 확인 필요"
  current_state="systemctl 미존재로 NIS/NIS+ 서비스 활성 여부 자동 점검 불가"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# NIS(yp) 서비스 활성 여부 확인
for u in "${nis_units[@]}"; do
  if systemctl is-active --quiet "${u}.service" 2>/dev/null; then
    nis_active+=("${u}.service")
  fi
done

# NIS+ 서비스 활성 여부 확인
for u in "${nisplus_units[@]}"; do
  if systemctl is-active --quiet "${u}.service" 2>/dev/null; then
    nisplus_active+=("${u}.service")
  fi
done

# 최종 판정 (기준서 판단 기준 그대로)
if (( ${#nis_active[@]} > 0 )); then
  status="취약"
  current_state="NIS 서비스 활성: $(printf "%s " "${nis_active[@]}")"
elif (( ${#nisplus_active[@]} > 0 )); then
  status="양호"
  current_state="NIS 비활성 + NIS+ 사용: $(printf "%s " "${nisplus_active[@]}")"
else
  status="양호"
  current_state="NIS/NIS+ 서비스 미사용(활성 서비스 미검출)"
fi

printf "%s\n%s\n" "$status" "$current_state"