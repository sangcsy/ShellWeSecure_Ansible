#!/bin/bash
################################################################################
# 자동조치: U-01
# 항목명: root 계정 원격 접속 제한
# 조치 내용: PermitRootLogin no 적용
#
# 사용법: U-01.sh <MODE> <BACKUP_DIR>
#   MODE: "apply" | "dry-run"
# 출력 (2줄):
#   Line 1: ACTION_STATUS (조치완료|조치불필요|조치실패|롤백완료|DRY-RUN)
#   Line 2: ACTION_DETAIL
################################################################################

MODE="${1:-dry-run}"
BACKUP_DIR="${2:-}"
SSHD_CONFIG="/etc/ssh/sshd_config"

# -----------------------------
# ssh 서비스 유닛명 탐지 (Ubuntu: ssh, RHEL계열: sshd)
# -----------------------------
detect_ssh_service() {
  local s=""
  if command -v systemctl >/dev/null 2>&1; then
    if systemctl list-unit-files 2>/dev/null | awk '{print $1}' | grep -qx "sshd.service"; then
      s="sshd"
    elif systemctl list-unit-files 2>/dev/null | awk '{print $1}' | grep -qx "ssh.service"; then
      s="ssh"
    else
      if systemctl is-active --quiet sshd 2>/dev/null; then
        s="sshd"
      elif systemctl is-active --quiet ssh 2>/dev/null; then
        s="ssh"
      fi
    fi
  fi
  echo "$s"
}

svc="$(detect_ssh_service)"

# SSH 서비스 미사용 시 조치 불필요 (둘 다 탐지 실패면 수동 확인 쪽이지만, 여기선 보수적으로 실패 처리)
if [[ -z "$svc" ]]; then
  printf "%s\n%s\n" "조치실패" "SSH 서비스 유닛(sshd/ssh) 탐지 불가"
  exit 0
fi

if command -v systemctl >/dev/null 2>&1; then
  active_state="$(systemctl is-active "$svc" 2>/dev/null || true)"
  if [[ "$active_state" != "active" ]]; then
    printf "%s\n%s\n" "조치불필요" "SSH 서비스 미사용(${svc} 비실행)"
    exit 0
  fi
fi

if [[ ! -f "$SSHD_CONFIG" ]]; then
  printf "%s\n%s\n" "조치실패" "SSH 설정 파일(${SSHD_CONFIG}) 없음"
  exit 0
fi

# 현재 적용값 확인(Include 반영)
permit_root_login=""
if command -v sshd >/dev/null 2>&1; then
  permit_root_login="$(sshd -T 2>/dev/null | awk '$1=="permitrootlogin"{print $2; exit}')"
fi

# 보조: sshd_config 파싱
if [[ -z "$permit_root_login" ]]; then
  permit_root_login="$(awk '
    /^[[:space:]]*#/ { next }
    /^[[:space:]]*PermitRootLogin([[:space:]]+|[[:space:]]*$)/ {
      if (NF >= 2) { print $2; exit }
    }
  ' "$SSHD_CONFIG" 2>/dev/null)"
fi

prl="$(echo "$permit_root_login" | tr '[:upper:]' '[:lower:]')"
if [[ "$prl" == "no" ]]; then
  printf "%s\n%s\n" "조치불필요" "PermitRootLogin=no (이미 기준 충족) [service=${svc}]"
  exit 0
fi

# Dry-run
if [[ "$MODE" == "dry-run" ]]; then
  printf "%s\n%s\n" "DRY-RUN" "변경 예정: PermitRootLogin no 설정 (현재: ${permit_root_login:-미설정}) [service=${svc}]"
  exit 0
fi

# Backup
if [[ -z "$BACKUP_DIR" ]]; then
  printf "%s\n%s\n" "조치실패" "백업 디렉토리가 지정되지 않음"
  exit 0
fi

mkdir -p "$BACKUP_DIR" 2>/dev/null
BACKUP_FILE="${BACKUP_DIR}/sshd_config.bak"
cp -p "$SSHD_CONFIG" "$BACKUP_FILE" 2>/dev/null
if [[ ! -f "$BACKUP_FILE" ]]; then
  printf "%s\n%s\n" "조치실패" "sshd_config 백업 실패"
  exit 0
fi

# Apply fix (기존 파일 수정 방식: 최소 변경)
if grep -qE '^[[:space:]]*#?[[:space:]]*PermitRootLogin\b' "$SSHD_CONFIG"; then
  sed -i 's/^[[:space:]]*#\?[[:space:]]*PermitRootLogin.*/PermitRootLogin no/' "$SSHD_CONFIG"
else
  echo "PermitRootLogin no" >> "$SSHD_CONFIG"
fi

# Syntax verify
if command -v sshd >/dev/null 2>&1; then
  if ! sshd -t 2>/dev/null; then
    cp -p "$BACKUP_FILE" "$SSHD_CONFIG" 2>/dev/null
    rm -f "$BACKUP_FILE" 2>/dev/null
    printf "%s\n%s\n" "롤백완료" "sshd_config 문법 오류 감지, 원본 복원 완료"
    exit 0
  fi
fi

# Reload/Restart service to apply
if command -v systemctl >/dev/null 2>&1; then
  systemctl reload "$svc" 2>/dev/null || systemctl restart "$svc" 2>/dev/null || true
fi

# Verify applied value (Include 반영)
new_prl=""
if command -v sshd >/dev/null 2>&1; then
  new_prl="$(sshd -T 2>/dev/null | awk '$1=="permitrootlogin"{print $2; exit}')"
fi
if [[ -z "$new_prl" ]]; then
  new_prl="$(awk '
    /^[[:space:]]*#/ { next }
    /^[[:space:]]*PermitRootLogin([[:space:]]+|[[:space:]]*$)/ { if (NF >= 2) { print $2; exit } }
  ' "$SSHD_CONFIG" 2>/dev/null)"
fi

new_prl_lower="$(echo "$new_prl" | tr '[:upper:]' '[:lower:]')"
if [[ "$new_prl_lower" == "no" ]]; then
  printf "%s\n%s\n" "조치완료" "PermitRootLogin no 설정 완료 (이전: ${permit_root_login:-미설정}) [service=${svc}]"
  exit 0
fi

# Rollback
cp -p "$BACKUP_FILE" "$SSHD_CONFIG" 2>/dev/null
rm -f "$BACKUP_FILE" 2>/dev/null
printf "%s\n%s\n" "롤백완료" "검증 실패로 롤백 수행 (PermitRootLogin=${new_prl})"
