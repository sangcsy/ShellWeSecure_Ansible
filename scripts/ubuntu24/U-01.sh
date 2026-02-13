#!/bin/bash
################################################################################
# KISA 취약점 분석: U-01
# 항목명: root 계정 원격 접속 제한
# 출력 규칙:
#   1번째 줄: STATUS (양호|취약|수동 확인 필요|점검 불가)
#   2번째 줄: CURRENT_STATE
################################################################################

status="수동 확인 필요"
current_state="root 원격 접속 제한 설정 확인 필요"

SSHD_CONFIG="/etc/ssh/sshd_config"

# -----------------------------
# 공통: ssh 서비스 유닛명 탐지 (Ubuntu: ssh, RHEL계열: sshd)
# -----------------------------
svc=""
if command -v systemctl >/dev/null 2>&1; then
  if systemctl list-unit-files 2>/dev/null | awk '{print $1}' | grep -qx "sshd.service"; then
    svc="sshd"
  elif systemctl list-unit-files 2>/dev/null | awk '{print $1}' | grep -qx "ssh.service"; then
    svc="ssh"
  else
    # 유닛파일 목록에 없어도 실행중일 수 있으니 active 체크를 둘 다 해봄
    if systemctl is-active --quiet sshd 2>/dev/null; then
      svc="sshd"
    elif systemctl is-active --quiet ssh 2>/dev/null; then
      svc="ssh"
    fi
  fi

  if [[ -z "$svc" ]]; then
    status="수동 확인 필요"
    current_state="SSH 서비스 유닛(sshd/ssh) 탐지 불가. 수동 확인 필요"
    printf "%s\n%s\n" "$status" "$current_state"
    exit 0
  fi

  active_state="$(systemctl is-active "$svc" 2>/dev/null || true)"
  if [[ "$active_state" != "active" ]]; then
    status="양호"
    current_state="원격터미널(SSH) 미사용: ${svc} 비실행(is-active=${active_state})"
    printf "%s\n%s\n" "$status" "$current_state"
    exit 0
  fi
else
  status="수동 확인 필요"
  current_state="systemctl 없음. SSH 서비스 사용 여부 수동 확인 필요"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# -----------------------------
# 1) 실제 적용값 우선 확인 (Include/Match 반영)
# -----------------------------
permit_root_login=""
if command -v sshd >/dev/null 2>&1; then
  permit_root_login="$(sshd -T 2>/dev/null | awk '$1=="permitrootlogin"{print $2; exit}')"
fi

# -----------------------------
# 2) 보조: sshd_config 직접 파싱
# -----------------------------
if [[ -z "$permit_root_login" ]]; then
  if [[ ! -f "$SSHD_CONFIG" ]]; then
    status="수동 확인 필요"
    current_state="SSH 설정 파일(${SSHD_CONFIG}) 없음(설치/경로 확인 필요)"
    printf "%s\n%s\n" "$status" "$current_state"
    exit 0
  fi

  permit_root_login="$(
    awk '
      /^[[:space:]]*#/ { next }
      /^[[:space:]]*PermitRootLogin([[:space:]]+|[[:space:]]*$)/ {
        if (NF >= 2) { print $2; exit }
      }
    ' "$SSHD_CONFIG" 2>/dev/null
  )"
fi

# -----------------------------
# 3) 평가 (KISA: PermitRootLogin no 만 양호)
# -----------------------------
if [[ -z "$permit_root_login" ]]; then
  status="수동 확인 필요"
  current_state="PermitRootLogin 확인 불가. 'sshd -T | grep permitrootlogin'로 확인 필요"
else
  prl="$(echo "$permit_root_login" | tr '[:upper:]' '[:lower:]')"
  if [[ "$prl" == "no" ]]; then
    status="양호"
    current_state="SSH 사용 중, root 직접 접속 차단(PermitRootLogin=no) [service=${svc}]"
  else
    status="취약"
    current_state="SSH 사용 중, root 직접 접속 허용(PermitRootLogin=${prl}) [service=${svc}]"
  fi
fi

printf "%s\n%s\n" "$status" "$current_state"
