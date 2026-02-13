#!/bin/bash

################################################################################
# 자동조치: U-19
# 항목명: /etc/hosts 파일 소유자 및 권한 설정
# 조치 내용: /etc/hosts 소유자를 root로, 권한을 644로 설정
#
# 사용법: U-19.sh <MODE> <BACKUP_DIR>
#   MODE: "apply" | "dry-run"
#   BACKUP_DIR: 백업 저장 경로 (apply 모드 시)
#
# 출력 (2줄):
#   Line 1: ACTION_STATUS (조치완료|조치불필요|조치실패|롤백완료|DRY-RUN)
#   Line 2: ACTION_DETAIL (상세 설명)
################################################################################

MODE="${1:-dry-run}"
BACKUP_DIR="${2:-}"
TARGET="/etc/hosts"
REQUIRED_OWNER="root"
REQUIRED_PERM="644"

# ========== STEP 1: Pre-check ==========
if [[ ! -e "$TARGET" ]]; then
  printf "%s\n%s\n" "조치실패" "/etc/hosts 파일이 존재하지 않음"
  exit 0
fi

owner="$(stat -c '%U' "$TARGET" 2>/dev/null)"
perm="$(stat -c '%a' "$TARGET" 2>/dev/null)"

if [[ "$owner" == "$REQUIRED_OWNER" && "$perm" == "$REQUIRED_PERM" ]]; then
  printf "%s\n%s\n" "조치불필요" "/etc/hosts owner=${owner}, perm=${perm} (이미 기준 충족)"
  exit 0
fi

# ========== STEP 2: Dry-run ==========
if [[ "$MODE" == "dry-run" ]]; then
  changes=""
  [[ "$owner" != "$REQUIRED_OWNER" ]] && changes="chown root:root ${TARGET}"
  [[ "$perm" != "$REQUIRED_PERM" ]] && changes="${changes:+$changes; }chmod ${REQUIRED_PERM} ${TARGET}"
  printf "%s\n%s\n" "DRY-RUN" "변경 예정: ${changes} (현재 owner=${owner}, perm=${perm})"
  exit 0
fi

# ========== STEP 3: Backup ==========
if [[ -z "$BACKUP_DIR" ]]; then
  printf "%s\n%s\n" "조치실패" "백업 디렉토리가 지정되지 않음"
  exit 0
fi

BACKUP_FILE="${BACKUP_DIR}/etc_hosts.meta"
echo "OWNER=${owner}" > "$BACKUP_FILE"
echo "PERM=${perm}" >> "$BACKUP_FILE"

if [[ ! -f "$BACKUP_FILE" ]]; then
  printf "%s\n%s\n" "조치실패" "백업 파일 생성 실패: ${BACKUP_FILE}"
  exit 0
fi

# ========== STEP 4: Apply fix ==========
chown root:root "$TARGET" 2>/dev/null
chmod "$REQUIRED_PERM" "$TARGET" 2>/dev/null

# ========== STEP 5: Verify ==========
new_owner="$(stat -c '%U' "$TARGET" 2>/dev/null)"
new_perm="$(stat -c '%a' "$TARGET" 2>/dev/null)"

if [[ "$new_owner" == "$REQUIRED_OWNER" && "$new_perm" == "$REQUIRED_PERM" ]]; then
  # 조치 완료 후 백업 파일 정리
  rm -f "$BACKUP_FILE" 2>/dev/null
  printf "%s\n%s\n" "조치완료" "/etc/hosts owner=${new_owner}, perm=${new_perm} (이전: owner=${owner}, perm=${perm})"
  exit 0
fi

# ========== Rollback ==========
if [[ -f "$BACKUP_FILE" ]]; then
  source "$BACKUP_FILE"
  chown "${OWNER}:root" "$TARGET" 2>/dev/null
  chmod "$PERM" "$TARGET" 2>/dev/null
  # 롤백 완료 후 백업 파일 정리
  rm -f "$BACKUP_FILE" 2>/dev/null
  printf "%s\n%s\n" "롤백완료" "검증 실패로 롤백 수행 (owner=${new_owner}, perm=${new_perm})"
else
  printf "%s\n%s\n" "조치실패" "검증 실패, 롤백 불가 (백업 없음)"
fi
