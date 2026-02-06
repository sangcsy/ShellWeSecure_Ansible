#!/bin/bash

################################################################################
# KISA 취약점 분석: U-01
# 항목명: root 계정 원격 접속 제한
# 점검 내용: /etc/ssh/sshd_config에서 PermitRootLogin 설정 확인
# 판단 기준:
#   양호: PermitRootLogin이 no로 설정되어 있거나 sshd 비활성화
#   취약: PermitRootLogin이 yes 또는 허용되는 다른 값(prohibit-password 등)
# 위험도: 상
################################################################################

# 출력 규칙:
# 1번째 줄: STATUS (양호|취약|수동 확인 필요|점검 불가)
# 2번째 줄: CURRENT_STATE (요약 문자열)

status="양호"
current_state="root 원격 접속 제한 설정 확인 필요"

SSHD_CONFIG="/etc/ssh/sshd_config"

# root 권한 권고(필수는 아님: sshd_config 읽기만 하면 일반계정도 가능)
# 그래도 네 프레임에 맞춰 점검 불가 처리할지 선택 가능
if [[ $EUID -ne 0 ]]; then
  status="점검 불가"
  current_state="root 권한 필요(sudo로 실행)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# 0) SSH 데몬 동작 여부 확인(비활성 시 양호 처리)
# - enabled/active 둘 다 아니면 실질적으로 root 원격 접속이 불가하므로 양호로 판단(너의 판단기준에 맞춤)
if command -v systemctl >/dev/null 2>&1; then
  sshd_active="$(systemctl is-active sshd 2>/dev/null || true)"
  sshd_enabled="$(systemctl is-enabled sshd 2>/dev/null || true)"

  if [[ "$sshd_active" != "active" && "$sshd_enabled" != "enabled" ]]; then
    status="양호"
    current_state="sshd 비활성화 상태(is-active=${sshd_active}, is-enabled=${sshd_enabled})"
    printf "%s\n%s\n" "$status" "$current_state"
    exit 0
  fi
fi

# 1) sshd_config 존재 확인
if [[ ! -f "$SSHD_CONFIG" ]]; then
  status="수동 확인 필요"
  current_state="SSH 설정 파일(${SSHD_CONFIG}) 없음(설치/경로 확인 필요)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# 2) PermitRootLogin 값 추출 (주석 제외, 첫 번째 유효값)
permit_root_login="$(
  awk '
    /^[[:space:]]*#/ { next }
    /^[[:space:]]*PermitRootLogin[[:space:]]+/ {
      print $2; exit
    }
  ' "$SSHD_CONFIG" 2>/dev/null
)"

# 3) 값에 따른 평가
if [[ -z "$permit_root_login" ]]; then
  # Rocky9(OpenSSH 최신)은 기본값이 "prohibit-password" 쪽으로 가는 경우가 많아서,
  # "설정 미존재"를 무조건 yes로 단정하면 오탐 가능.
  # KISA 정책상 명시 설정 권고를 위해 "수동 확인 필요"로 두는 게 안전.
  status="수동 확인 필요"
  current_state="PermitRootLogin 미설정(기본값 적용). sshd -T로 실제 적용값 확인 권고"
else
  prl="$(echo "$permit_root_login" | tr '[:upper:]' '[:lower:]')"
  case "$prl" in
    no)
      status="양호"
      current_state="PermitRootLogin=no (root 원격 접속 차단)"
      ;;
    yes)
      status="취약"
      current_state="PermitRootLogin=yes (root 원격 접속 허용)"
      ;;
    prohibit-password|without-password)
      status="취약"
      current_state="PermitRootLogin=${prl} (키 기반 root 로그인 허용)"
      ;;
    forced-commands-only)
      status="취약"
      current_state="PermitRootLogin=${prl} (명령 제한 root 로그인 허용)"
      ;;
    *)
      status="취약"
      current_state="PermitRootLogin=${prl} (허용 설정으로 판단)"
      ;;
  esac
fi

printf "%s\n%s\n" "$status" "$current_state"