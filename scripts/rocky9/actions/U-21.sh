#!/bin/bash

################################################################################
# 자동조치: U-21
# 항목명: /etc/(r)syslog.conf 파일 소유자 및 권한 설정
# 조치 내용: syslog 설정 파일 소유자를 root로, 권한을 640으로 설정
#
# 사용법: U-21.sh <MODE> <BACKUP_DIR>
#   MODE: "apply" | "dry-run"
#   BACKUP_DIR: 백업 저장 경로 (apply 모드 시)
#
# 출력 (2줄):
#   Line 1: ACTION_STATUS (조치완료|조치불필요|조치실패|롤백완료|DRY-RUN)
#   Line 2: ACTION_DETAIL (상세 설명)
################################################################################

MODE="${1:-dry-run}"
BACKUP_DIR="${2:-}"
REQUIRED_OWNER="root"
REQUIRED_PERM="640"

TARGET_FILES=("/etc/syslog.conf" "/etc/rsyslog.conf" "/etc/syslog-ng.conf")

# ========== STEP 1: Pre-check ==========
checked_files=0
vuln_files=()
ok_files=()

for file in "${TARGET_FILES[@]}"; do
  [[ ! -f "$file" ]] && continue
  ((checked_files++))

  owner="$(stat -c '%U' "$file" 2>/dev/null)"
  perm="$(stat -c '%a' "$file" 2>/dev/null)"
  perm4="$(printf "%04d" "$perm")"
  s_perm="${perm4:0:1}"
  u_perm="${perm4:1:1}"
  g_perm="${perm4:2:1}"
  o_perm="${perm4:3:1}"

  is_vuln=false
  [[ "$owner" != "root" && "$owner" != "bin" && "$owner" != "sys" ]] && is_vuln=true
  [[ "$s_perm" != "0" ]] && is_vuln=true
  [[ "$u_perm" != "6" && "$u_perm" != "4" ]] && is_vuln=true
  [[ "$g_perm" != "4" && "$g_perm" != "0" ]] && is_vuln=true
  [[ "$o_perm" != "0" ]] && is_vuln=true

  if [[ "$is_vuln" == true ]]; then
    vuln_files+=("${file}:owner=${owner},perm=${perm}")
  else
    ok_files+=("${file}:owner=${owner},perm=${perm}")
  fi
done

if [[ "$checked_files" -eq 0 ]]; then
  printf "%s\n%s\n" "조치실패" "syslog 관련 설정 파일 없음"
  exit 0
fi

if [[ ${#vuln_files[@]} -eq 0 ]]; then
  printf "%s\n%s\n" "조치불필요" "모든 syslog 파일 소유자 및 권한(640 이하) 양호"
  exit 0
fi

# ========== STEP 2: Dry-run ==========
if [[ "$MODE" == "dry-run" ]]; then
  detail=""
  for vf in "${vuln_files[@]}"; do
    file="${vf%%:*}"
    detail="${detail:+$detail; }chown root ${file}; chmod 640 ${file}"
  done
  printf "%s\n%s\n" "DRY-RUN" "변경 예정: ${detail}"
  exit 0
fi

# ========== STEP 3: Backup ==========
if [[ -z "$BACKUP_DIR" ]]; then
  printf "%s\n%s\n" "조치실패" "백업 디렉토리가 지정되지 않음"
  exit 0
fi

BACKUP_FILE="${BACKUP_DIR}/syslog_conf.meta"
> "$BACKUP_FILE"
for vf in "${vuln_files[@]}"; do
  file="${vf%%:*}"
  owner="$(stat -c '%U' "$file" 2>/dev/null)"
  perm="$(stat -c '%a' "$file" 2>/dev/null)"
  echo "${file}|${owner}|${perm}" >> "$BACKUP_FILE"
done

if [[ ! -f "$BACKUP_FILE" ]]; then
  printf "%s\n%s\n" "조치실패" "백업 파일 생성 실패: ${BACKUP_FILE}"
  exit 0
fi

# ========== STEP 4: Apply fix ==========
for vf in "${vuln_files[@]}"; do
  file="${vf%%:*}"
  chown root "$file" 2>/dev/null
  chmod "$REQUIRED_PERM" "$file" 2>/dev/null
done

# ========== STEP 5: Verify ==========
verify_ok=true
verify_detail=""
for vf in "${vuln_files[@]}"; do
  file="${vf%%:*}"
  new_owner="$(stat -c '%U' "$file" 2>/dev/null)"
  new_perm="$(stat -c '%a' "$file" 2>/dev/null)"
  if [[ "$new_perm" != "$REQUIRED_PERM" ]]; then
    verify_ok=false
    verify_detail="${verify_detail:+$verify_detail; }${file}: owner=${new_owner},perm=${new_perm}"
  fi
done

if [[ "$verify_ok" == true ]]; then
  # 조치 완료 후 백업 파일 정리
  rm -f "$BACKUP_FILE" 2>/dev/null
  printf "%s\n%s\n" "조치완료" "syslog 설정 파일 ${#vuln_files[@]}개 권한 조치 완료 (640, owner=root)"
  exit 0
fi

# ========== Rollback ==========
while IFS='|' read -r file orig_owner orig_perm; do
  [[ -z "$file" ]] && continue
  chown "$orig_owner" "$file" 2>/dev/null
  chmod "$orig_perm" "$file" 2>/dev/null
done < "$BACKUP_FILE"

# 롤백 완료 후 백업 파일 정리
rm -f "$BACKUP_FILE" 2>/dev/null
printf "%s\n%s\n" "롤백완료" "검증 실패로 롤백 수행: ${verify_detail}"
