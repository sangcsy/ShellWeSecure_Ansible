#!/bin/bash

################################################################################
# 자동조치: U-01
# 항목명: root 계정 원격 접속 제한
# 조치 내용: sshd_config에서 PermitRootLogin no 설정
#
# 사용법: U-01.sh <MODE> <BACKUP_DIR>
#   MODE: "apply" | "dry-run"
#   BACKUP_DIR: 백업 저장 경로 (apply 모드 시)
#
# 출력 (2줄):
#   Line 1: ACTION_STATUS (조치완료|조치불필요|조치실패|롤백완료|DRY-RUN)
#   Line 2: ACTION_DETAIL (상세 설명)
################################################################################

MODE="${1:-dry-run}"
BACKUP_DIR="${2:-}"
SSHD_CONFIG="/etc/ssh/sshd_config"

# ========== STEP 1: Pre-check ==========
# SSH 서비스 미사용 시 조치 불필요
if command -v systemctl >/dev/null 2>&1; then
  sshd_active="$(systemctl is-active sshd 2>/dev/null || true)"
  if [[ "$sshd_active" != "active" ]]; then
    printf "%s\n%s\n" "조치불필요" "SSH 서비스 미사용(sshd 비실행)"
    exit 0
  fi
fi

if [[ ! -f "$SSHD_CONFIG" ]]; then
  printf "%s\n%s\n" "조치실패" "SSH 설정 파일(${SSHD_CONFIG}) 없음"
  exit 0
fi

# 현재 설정 확인
permit_root_login=""
if command -v sshd >/dev/null 2>&1; then
  permit_root_login="$(sshd -T 2>/dev/null | awk '$1=="permitrootlogin"{print $2; exit}')"
fi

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
  printf "%s\n%s\n" "조치불필요" "PermitRootLogin=no (이미 기준 충족)"
  exit 0
fi

# ========== STEP 2: Dry-run ==========
if [[ "$MODE" == "dry-run" ]]; then
  printf "%s\n%s\n" "DRY-RUN" "변경 예정: ${SSHD_CONFIG}에서 PermitRootLogin no 설정 (현재: ${permit_root_login:-미설정})"
  exit 0
fi

# ========== STEP 3: Backup ==========
if [[ -z "$BACKUP_DIR" ]]; then
  printf "%s\n%s\n" "조치실패" "백업 디렉토리가 지정되지 않음"
  exit 0
fi

BACKUP_FILE="${BACKUP_DIR}/sshd_config.bak"
cp -p "$SSHD_CONFIG" "$BACKUP_FILE" 2>/dev/null

if [[ ! -f "$BACKUP_FILE" ]]; then
  printf "%s\n%s\n" "조치실패" "sshd_config 백업 실패"
  exit 0
fi

# ========== STEP 4: Apply fix ==========
# 기존 PermitRootLogin 설정이 있으면 변경, 없으면 추가
if grep -qE '^[[:space:]]*#?[[:space:]]*PermitRootLogin' "$SSHD_CONFIG"; then
  sed -i 's/^[[:space:]]*#\?[[:space:]]*PermitRootLogin.*/PermitRootLogin no/' "$SSHD_CONFIG"
else
  echo "PermitRootLogin no" >> "$SSHD_CONFIG"
fi

# ========== STEP 5: Verify ==========
# sshd -t로 설정 문법 검증
if command -v sshd >/dev/null 2>&1; then
  if ! sshd -t 2>/dev/null; then
    # 문법 오류 → 롤백
    cp -p "$BACKUP_FILE" "$SSHD_CONFIG" 2>/dev/null
    rm -f "$BACKUP_FILE" 2>/dev/null
    printf "%s\n%s\n" "롤백완료" "sshd_config 문법 오류 감지, 원본 복원 완료"
    exit 0
  fi
fi

# 실제 설정값 확인
new_prl=""
if command -v sshd >/dev/null 2>&1; then
  new_prl="$(sshd -T 2>/dev/null | awk '$1=="permitrootlogin"{print $2; exit}')"
fi

if [[ -z "$new_prl" ]]; then
  new_prl="$(awk '
    /^[[:space:]]*#/ { next }
    /^[[:space:]]*PermitRootLogin([[:space:]]+|[[:space:]]*$)/ {
      if (NF >= 2) { print $2; exit }
    }
  ' "$SSHD_CONFIG" 2>/dev/null)"
fi

new_prl_lower="$(echo "$new_prl" | tr '[:upper:]' '[:lower:]')"

if [[ "$new_prl_lower" == "no" ]]; then
  printf "%s\n%s\n" "조치완료" "PermitRootLogin no 설정 완료 (이전: ${permit_root_login:-미설정})"
  exit 0
fi

# ========== Rollback ==========
cp -p "$BACKUP_FILE" "$SSHD_CONFIG" 2>/dev/null
rm -f "$BACKUP_FILE" 2>/dev/null
printf "%s\n%s\n" "롤백완료" "검증 실패로 롤백 수행 (PermitRootLogin=${new_prl})"
