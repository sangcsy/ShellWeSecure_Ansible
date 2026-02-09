#!/bin/bash

################################################################################
# KISA 취약점 분석: U-41
# 항목명: 불필요한 automountd 제거
# 점검 내용: automountd(autofs) 서비스의 불필요한 사용 여부 점검
# 판단 기준:
#   양호: automountd(autofs) 서비스가 비활성화(또는 미설치)된 경우
#   취약: automountd(autofs) 서비스가 활성화(또는 자동 시작 설정)된 경우
# 위험도: 상
################################################################################

status="양호"
current_state="automountd(autofs) 미사용(미설치/비활성화)로 판단"

svc="autofs"
pkg="autofs"

installed="unknown"
active="unknown"
enabled="unknown"

# --------------------------------------------------
# 1) 패키지 설치 여부 확인 (Rocky9: rpm 기반)
# --------------------------------------------------
# rpm 조회가 가능하면 autofs 패키지 설치 여부를 판단
if command -v rpm >/dev/null 2>&1; then
  if rpm -q "$pkg" >/dev/null 2>&1; then
    installed="yes"
  else
    installed="no"
  fi
else
  # if: rpm이 없으면 설치 여부 판단이 어려우므로 수동 확인 필요
  installed="unknown"
fi

# --------------------------------------------------
# 2) 서비스 활성/자동시작 여부 확인 (systemd)
# --------------------------------------------------
# systemctl이 있으면 active/enabled 상태를 확인
if command -v systemctl >/dev/null 2>&1; then
  if systemctl is-active --quiet "${svc}.service" 2>/dev/null; then
    active="yes"
  else
    active="no"
  fi

  # if: enabled(부팅 자동시작) 상태면 사용 중일 가능성이 높음
  if systemctl is-enabled --quiet "${svc}.service" 2>/dev/null; then
    enabled="yes"
  else
    enabled="no"
  fi
else
  # if: systemctl이 없으면 서비스 상태 확인이 어려우므로 수동 확인 필요
  active="unknown"
  enabled="unknown"
fi

# --------------------------------------------------
# 3) 최종 판정 로직
# --------------------------------------------------
# 설치 여부조차 판단이 불가능하면 수동 확인 필요
if [[ "$installed" == "unknown" || "$active" == "unknown" || "$enabled" == "unknown" ]]; then
  status="수동 확인 필요"
  current_state="autofs 설치/서비스 상태 자동 판별 불가(rpm/systemctl 확인 필요)"

# autofs가 설치되어 있고 서비스가 active면 취약
elif [[ "$installed" == "yes" && "$active" == "yes" ]]; then
  status="취약"
  current_state="autofs 설치됨 + 서비스 활성: ${svc}.service active"

# autofs가 설치되어 있고 enabled(자동시작)이면 취약
elif [[ "$installed" == "yes" && "$enabled" == "yes" ]]; then
  status="취약"
  current_state="autofs 설치됨 + 자동시작 설정: ${svc}.service enabled"

# autofs 미설치면 양호
elif [[ "$installed" == "no" ]]; then
  status="양호"
  current_state="autofs 미설치"

# else: 설치되어 있지만 active도 아니고 enabled도 아님(비활성화) -> 양호
else
  status="양호"
  current_state="autofs 설치됨(비활성): active=no, enabled=no"
fi

printf "%s\n%s\n" "$status" "$current_state"