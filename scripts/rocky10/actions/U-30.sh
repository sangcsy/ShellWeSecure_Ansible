#!/bin/bash

################################################################################
# 자동조치: U-30
# 항목명: UMASK 설정 관리
# 조치 내용: /etc/profile에 umask 022 설정
#
# 사용법: U-30.sh <MODE> <BACKUP_DIR>
#   MODE: "apply" | "dry-run"
#   BACKUP_DIR: 백업 저장 경로 (apply 모드 시)
#
# 출력 (2줄):
#   Line 1: ACTION_STATUS (조치완료|조치불필요|조치실패|롤백완료|DRY-RUN)
#   Line 2: ACTION_DETAIL (상세 설명)
################################################################################

MODE="${1:-dry-run}"
BACKUP_DIR="${2:-}"
TARGET="/etc/profile"
REQUIRED_UMASK="022"

# ========== STEP 1: Pre-check ==========
# /etc/profile, /etc/bashrc, /etc/login.defs에서 UMASK 확인
umask_value="$(
  grep -Ehi '^[[:space:]]*(umask|UMASK)[[:space:]=]+[0-9]{3}' \
    /etc/profile /etc/bashrc /etc/login.defs 2>/dev/null \
  | grep -vE '^[[:space:]]*#' \
  | head -1 \
  | grep -oE '[0-9]{3}'
)"

if [[ "$umask_value" == "022" || "$umask_value" == "027" ]]; then
  printf "%s\n%s\n" "조치불필요" "UMASK=${umask_value} (이미 기준 충족)"
  exit 0
fi

if [[ ! -f "$TARGET" ]]; then
  printf "%s\n%s\n" "조치실패" "/etc/profile 파일이 존재하지 않음"
  exit 0
fi

# ========== STEP 2: Dry-run ==========
if [[ "$MODE" == "dry-run" ]]; then
  if [[ -n "$umask_value" ]]; then
    printf "%s\n%s\n" "DRY-RUN" "변경 예정: /etc/profile의 umask ${umask_value} -> umask ${REQUIRED_UMASK}"
  else
    printf "%s\n%s\n" "DRY-RUN" "변경 예정: /etc/profile에 umask ${REQUIRED_UMASK} 추가"
  fi
  exit 0
fi

# ========== STEP 3: Backup ==========
if [[ -z "$BACKUP_DIR" ]]; then
  printf "%s\n%s\n" "조치실패" "백업 디렉토리가 지정되지 않음"
  exit 0
fi

BACKUP_FILE="${BACKUP_DIR}/etc_profile_umask.bak"
cp -p "$TARGET" "$BACKUP_FILE" 2>/dev/null

if [[ ! -f "$BACKUP_FILE" ]]; then
  printf "%s\n%s\n" "조치실패" "/etc/profile 백업 실패"
  exit 0
fi

# ========== STEP 4: Apply fix ==========
# /etc/profile에서 기존 umask 설정 확인
profile_umask="$(grep -Ehi '^[[:space:]]*(umask|UMASK)[[:space:]=]+[0-9]{3}' "$TARGET" 2>/dev/null | grep -vE '^[[:space:]]*#' | head -1)"

if [[ -n "$profile_umask" ]]; then
  # 기존 설정 변경
  sed -i 's/^[[:space:]]*[Uu][Mm][Aa][Ss][Kk][[:space:]]\+[0-9]\{3\}/umask '"${REQUIRED_UMASK}"'/' "$TARGET"
else
  # 새로 추가
  cat >> "$TARGET" << EOF

# KISA U-30: UMASK 설정 (자동조치 추가)
umask ${REQUIRED_UMASK}
EOF
fi

# ========== STEP 5: Verify ==========
new_umask="$(
  grep -Ehi '^[[:space:]]*(umask|UMASK)[[:space:]=]+[0-9]{3}' "$TARGET" 2>/dev/null \
  | grep -vE '^[[:space:]]*#' \
  | head -1 \
  | grep -oE '[0-9]{3}'
)"

if [[ "$new_umask" == "022" || "$new_umask" == "027" ]]; then
  printf "%s\n%s\n" "조치완료" "umask ${new_umask} 설정 완료 (이전: ${umask_value:-미설정})"
  exit 0
fi

# ========== Rollback ==========
cp -p "$BACKUP_FILE" "$TARGET" 2>/dev/null
# 롤백 완료 후 백업 파일 정리
rm -f "$BACKUP_FILE" 2>/dev/null
printf "%s\n%s\n" "롤백완료" "검증 실패로 롤백 수행 (umask=${new_umask:-확인불가})"
