#!/bin/bash

################################################################################
# KISA 취약점 분석: U-01
# 항목명: root 계정 원격 접속 제한
# 점검 내용: SSH 원격 서비스 사용 시 root 직접 접속 차단 여부 점검
#
# 판단 기준(KISA):
#   양호: 원격터미널 서비스를 사용하지 않거나(SSH 서비스 미사용),
#        사용 시 root 직접 접속을 차단한 경우(PermitRootLogin no)
#   취약: 원격터미널 서비스 사용 시 root 직접 접속을 허용한 경우
#
# 출력 규칙:
#   1번째 줄: STATUS (양호|취약|수동 확인 필요|점검 불가)
#   2번째 줄: CURRENT_STATE (요약 문자열)
################################################################################

status="수동 확인 필요"
current_state="root 원격 접속 제한 설정 확인 필요"

SSHD_CONFIG="/etc/ssh/sshd_config"

# 0) SSH 원격 서비스(=sshd) 사용 여부 확인
# - enabled 여부는 제외하고, 현재 실행 중(active)인지로만 판단
# - KISA: 원격터미널 서비스를 사용하지 않으면 양호
if command -v systemctl >/dev/null 2>&1; then
  sshd_active="$(systemctl is-active sshd 2>/dev/null || true)"

  if [[ "$sshd_active" != "active" ]]; then
    status="양호"
    current_state="원격터미널(SSH) 미사용: sshd 비실행(is-active=${sshd_active})"
    printf "%s\n%s\n" "$status" "$current_state"
    exit 0
  fi
else
  status="수동 확인 필요"
  current_state="systemctl 없음. SSH 서비스 사용 여부 수동 확인 필요"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# 1) SSH 사용 중이면, 실제 적용 PermitRootLogin 값을 우선 확인 (Include/Match 반영)
permit_root_login=""

if command -v sshd >/dev/null 2>&1; then
  permit_root_login="$(sshd -T 2>/dev/null | awk '$1=="permitrootlogin"{print $2; exit}')"
fi

# 2) sshd -T로 못 얻으면 sshd_config에서 추출(보조)
if [[ -z "$permit_root_login" ]]; then
  if [[ ! -f "$SSHD_CONFIG" ]]; then
    status="수동 확인 필요"
    current_state="SSH 설정 파일(${SSHD_CONFIG}) 없음(설치/경로 확인 필요)"
    printf "%s\n%s\n" "$status" "$current_state"
    exit 0
  fi

  # 파싱 정교화:
  # - 라인 시작(^) + 공백 허용 + 'PermitRootLogin' 정확 일치 + 공백/탭 구분
  # - 주석(#) 시작 라인은 제외
  permit_root_login="$(
    awk '
      /^[[:space:]]*#/ { next }
      /^[[:space:]]*PermitRootLogin([[:space:]]+|[[:space:]]*$)/ {
        # PermitRootLogin 단독 라인(값 없음)도 방지하려면 NF 체크
        if (NF >= 2) { print $2; exit }
      }
    ' "$SSHD_CONFIG" 2>/dev/null
  )"
fi

# 3) 평가 (KISA 기준: root 직접 원격 접속 차단은 "no"만 양호)
if [[ -z "$permit_root_login" ]]; then
  status="수동 확인 필요"
  current_state="PermitRootLogin 확인 불가. 'sshd -T | grep permitrootlogin'로 확인 필요"
else
  prl="$(echo "$permit_root_login" | tr '[:upper:]' '[:lower:]')"
  if [[ "$prl" == "no" ]]; then
    status="양호"
    current_state="SSH 사용 중, root 직접 접속 차단(PermitRootLogin=no)"
  else
    status="취약"
    current_state="SSH 사용 중, root 직접 접속 허용(PermitRootLogin=${prl})"
  fi
fi

printf "%s\n%s\n" "$status" "$current_state"
