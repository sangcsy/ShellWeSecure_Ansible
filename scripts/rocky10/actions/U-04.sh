#!/bin/bash

################################################################################
# 자동조치: U-04
# 항목명: 비밀번호 파일 보호
# 조치 내용: pwconv 실행하여 Shadow 비밀번호 사용 활성화
#
# 사용법: U-04.sh <MODE> <BACKUP_DIR>
#   MODE: "apply" | "dry-run"
#   BACKUP_DIR: 백업 저장 경로 (apply 모드 시)
#
# 출력 (2줄):
#   Line 1: ACTION_STATUS (조치완료|조치불필요|조치실패|롤백완료|DRY-RUN)
#   Line 2: ACTION_DETAIL (상세 설명)
################################################################################

MODE="${1:-dry-run}"
BACKUP_DIR="${2:-}"
PASSWD_FILE="/etc/passwd"
SHADOW_FILE="/etc/shadow"

# ========== STEP 1: Pre-check ==========
if [[ ! -f "$PASSWD_FILE" ]]; then
  printf "%s\n%s\n" "조치실패" "/etc/passwd 파일이 존재하지 않음"
  exit 0
fi

# /etc/passwd 두 번째 필드가 x가 아닌 계정 확인
VULN_USERS=()
while IFS=':' read -r user pass _; do
  [[ -z "$user" ]] && continue
  case "$pass" in
    x|X) : ;;  # 정상
    ""|"!"|"!!"|"*") : ;;  # 잠금/빈값 (pwconv로 해결 가능)
    *) VULN_USERS+=("$user") ;;  # 해시가 직접 저장됨
  esac
done < "$PASSWD_FILE"

if [[ ${#VULN_USERS[@]} -eq 0 && -f "$SHADOW_FILE" ]]; then
  # 모든 계정이 x이고 shadow 파일도 존재
  printf "%s\n%s\n" "조치불필요" "Shadow 비밀번호 이미 사용 중 (모든 계정 passwd 2nd field=x)"
  exit 0
fi

# ========== STEP 2: Dry-run ==========
if [[ "$MODE" == "dry-run" ]]; then
  if [[ ${#VULN_USERS[@]} -gt 0 ]]; then
    printf "%s\n%s\n" "DRY-RUN" "변경 예정: pwconv 실행 (취약 계정: $(IFS=', '; echo "${VULN_USERS[*]}"))"
  else
    printf "%s\n%s\n" "DRY-RUN" "변경 예정: pwconv 실행 (/etc/shadow 파일 생성/동기화)"
  fi
  exit 0
fi

# ========== STEP 3: Backup ==========
if [[ -z "$BACKUP_DIR" ]]; then
  printf "%s\n%s\n" "조치실패" "백업 디렉토리가 지정되지 않음"
  exit 0
fi

cp -p "$PASSWD_FILE" "${BACKUP_DIR}/etc_passwd.bak" 2>/dev/null
[[ -f "$SHADOW_FILE" ]] && cp -p "$SHADOW_FILE" "${BACKUP_DIR}/etc_shadow.bak" 2>/dev/null

BACKUP_FILE="${BACKUP_DIR}/etc_passwd.bak"
if [[ ! -f "$BACKUP_FILE" ]]; then
  printf "%s\n%s\n" "조치실패" "백업 파일 생성 실패"
  exit 0
fi

# ========== STEP 4: Apply fix ==========
if ! command -v pwconv >/dev/null 2>&1; then
  printf "%s\n%s\n" "조치실패" "pwconv 명령이 없음"
  exit 0
fi

pwconv 2>/dev/null
pwconv_rc=$?

if [[ $pwconv_rc -ne 0 ]]; then
  # pwconv 실패 시 롤백
  cp -p "${BACKUP_DIR}/etc_passwd.bak" "$PASSWD_FILE" 2>/dev/null
  [[ -f "${BACKUP_DIR}/etc_shadow.bak" ]] && cp -p "${BACKUP_DIR}/etc_shadow.bak" "$SHADOW_FILE" 2>/dev/null
  # 롤백 완료 후 백업 파일 정리
  rm -f "$BACKUP_FILE" "${BACKUP_DIR}/etc_shadow.bak" 2>/dev/null
  printf "%s\n%s\n" "롤백완료" "pwconv 실행 실패(rc=${pwconv_rc}), 원본 복원"
  exit 0
fi

# ========== STEP 5: Verify ==========
STILL_VULN=()
while IFS=':' read -r user pass _; do
  [[ -z "$user" ]] && continue
  case "$pass" in
    x|X|""|"!"|"!!"|"*") : ;;
    *) STILL_VULN+=("$user") ;;
  esac
done < "$PASSWD_FILE"

if [[ ${#STILL_VULN[@]} -eq 0 && -f "$SHADOW_FILE" ]]; then
  # 조치 완료 후 백업 파일 정리
  rm -f "$BACKUP_FILE" "${BACKUP_DIR}/etc_shadow.bak" 2>/dev/null
  printf "%s\n%s\n" "조치완료" "pwconv 실행 완료, Shadow 비밀번호 사용 활성화"
  exit 0
fi

# ========== Rollback ==========
cp -p "${BACKUP_DIR}/etc_passwd.bak" "$PASSWD_FILE" 2>/dev/null
[[ -f "${BACKUP_DIR}/etc_shadow.bak" ]] && cp -p "${BACKUP_DIR}/etc_shadow.bak" "$SHADOW_FILE" 2>/dev/null
# 롤백 완료 후 백업 파일 정리
rm -f "$BACKUP_FILE" "${BACKUP_DIR}/etc_shadow.bak" 2>/dev/null
printf "%s\n%s\n" "롤백완료" "검증 실패로 롤백 수행 (여전히 취약 계정: $(IFS=', '; echo "${STILL_VULN[*]}"))"
