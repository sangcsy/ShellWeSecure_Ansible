#!/bin/bash

################################################################################
# 자동조치: U-13
# 항목명: 안전한 비밀번호 암호화 알고리즘 사용
# 조치 내용:
#   1) /etc/login.defs에서 ENCRYPT_METHOD YESCRYPT 설정
#   2) PAM 설정(/etc/pam.d/system-auth, password-auth)에서
#      pam_unix.so의 암호화 알고리즘을 yescrypt로 변경
#   주의: 기존 취약 해시 계정은 비밀번호 재설정 필요 (자동조치 범위 밖)
#
# 사용법: U-13.sh <MODE> <BACKUP_DIR>
#   MODE: "apply" | "dry-run"
#   BACKUP_DIR: 백업 저장 경로 (apply 모드 시)
#
# 출력 (2줄):
#   Line 1: ACTION_STATUS (조치완료|조치불필요|조치실패|롤백완료|DRY-RUN)
#   Line 2: ACTION_DETAIL (상세 설명)
################################################################################

MODE="${1:-dry-run}"
BACKUP_DIR="${2:-}"
LOGIN_DEFS="/etc/login.defs"
PAM_FILES=(/etc/pam.d/system-auth /etc/pam.d/password-auth)
WEAK_ALGOS="md5|bigcrypt|blowfish"
TARGET_ALGO="yescrypt"

# ========== STEP 1: Pre-check ==========
if [[ ! -f "$LOGIN_DEFS" ]]; then
  printf "%s\n%s\n" "조치실패" "/etc/login.defs 파일이 존재하지 않음"
  exit 0
fi

# login.defs ENCRYPT_METHOD 확인
current_method="$(awk '!/^[[:space:]]*#/ && $1=="ENCRYPT_METHOD"{print $2; exit}' "$LOGIN_DEFS" 2>/dev/null)"
login_defs_ok=false
if [[ "$current_method" == "SHA512" || "$current_method" == "SHA256" || "$current_method" == "YESCRYPT" ]]; then
  login_defs_ok=true
fi

# PAM 설정에서 pam_unix.so 취약 알고리즘 확인
pam_vuln_files=()
pam_vuln_details=()
for pf in "${PAM_FILES[@]}"; do
  [[ ! -f "$pf" ]] && continue
  weak_algo=$(grep -v '^[[:space:]]*#' "$pf" 2>/dev/null \
    | grep -E 'pam_unix\.so' \
    | grep -oEi "\b(${WEAK_ALGOS})\b" \
    | head -1)
  if [[ -n "$weak_algo" ]]; then
    pam_vuln_files+=("$pf")
    pam_vuln_details+=("$(basename "$pf"):${weak_algo}")
  fi
done

# PAM에 sha512도 없고 취약하지도 않은 경우 → sha512 추가 필요 여부 확인
pam_no_algo_files=()
for pf in "${PAM_FILES[@]}"; do
  [[ ! -f "$pf" ]] && continue
  # 이미 취약 목록에 있으면 스킵
  already_vuln=false
  for vf in "${pam_vuln_files[@]}"; do
    [[ "$vf" == "$pf" ]] && { already_vuln=true; break; }
  done
  [[ "$already_vuln" == true ]] && continue

  # pam_unix.so 라인에 sha512/sha256/yescrypt가 있는지 확인
  if grep -v '^[[:space:]]*#' "$pf" 2>/dev/null | grep -qE 'pam_unix\.so'; then
    if ! grep -v '^[[:space:]]*#' "$pf" 2>/dev/null \
        | grep -E 'pam_unix\.so' \
        | grep -qEi '\b(sha512|sha256|yescrypt)\b'; then
      pam_no_algo_files+=("$pf")
    fi
  fi
done

if [[ "$login_defs_ok" == true && ${#pam_vuln_files[@]} -eq 0 && ${#pam_no_algo_files[@]} -eq 0 ]]; then
  printf "%s\n%s\n" "조치불필요" "ENCRYPT_METHOD=${current_method}, PAM 안전한 알고리즘 설정 양호 (이미 안전한 알고리즘)"
  exit 0
fi

# ========== STEP 2: Dry-run ==========
if [[ "$MODE" == "dry-run" ]]; then
  changes=""
  if [[ "$login_defs_ok" == false ]]; then
    changes="login.defs ENCRYPT_METHOD ${current_method:-미설정}→YESCRYPT"
  fi
  for detail in "${pam_vuln_details[@]}"; do
    changes="${changes:+$changes; }${detail}→${TARGET_ALGO}"
  done
  for pf in "${pam_no_algo_files[@]}"; do
    changes="${changes:+$changes; }$(basename "$pf") pam_unix.so에 ${TARGET_ALGO} 추가"
  done
  [[ -z "$changes" ]] && changes="설정 확인 필요"
  printf "%s\n%s\n" "DRY-RUN" "변경 예정: ${changes}"
  exit 0
fi

# ========== STEP 3: Backup ==========
if [[ -z "$BACKUP_DIR" ]]; then
  printf "%s\n%s\n" "조치실패" "백업 디렉토리가 지정되지 않음"
  exit 0
fi

BACKUP_META="${BACKUP_DIR}/u13_encrypt.meta"
> "$BACKUP_META"

# login.defs 백업
cp -p "$LOGIN_DEFS" "${BACKUP_DIR}/login_defs.bak" 2>/dev/null
echo "LOGIN_DEFS=${BACKUP_DIR}/login_defs.bak" >> "$BACKUP_META"

# 취약 PAM 파일 백업
all_pam_targets=()
for pf in "${pam_vuln_files[@]}" "${pam_no_algo_files[@]}"; do
  bak_name="$(echo "$pf" | tr '/' '_').bak"
  cp -p "$pf" "${BACKUP_DIR}/${bak_name}" 2>/dev/null
  echo "PAM|${pf}|${BACKUP_DIR}/${bak_name}" >> "$BACKUP_META"
  all_pam_targets+=("$pf")
done

if [[ ! -f "${BACKUP_DIR}/login_defs.bak" ]]; then
  printf "%s\n%s\n" "조치실패" "login.defs 백업 실패"
  exit 0
fi

# ========== STEP 4: Apply fix ==========
# 4-1) login.defs 수정
if [[ "$login_defs_ok" == false ]]; then
  if grep -qE '^[[:space:]]*#?[[:space:]]*ENCRYPT_METHOD' "$LOGIN_DEFS"; then
    sed -i 's/^[[:space:]]*#\?[[:space:]]*ENCRYPT_METHOD.*/ENCRYPT_METHOD YESCRYPT/' "$LOGIN_DEFS"
  else
    echo "ENCRYPT_METHOD YESCRYPT" >> "$LOGIN_DEFS"
  fi
fi

# 4-2) PAM 취약 알고리즘 → yescrypt 교체
for pf in "${pam_vuln_files[@]}"; do
  sed -i -E "/pam_unix\.so/s/\b(md5|bigcrypt|blowfish)\b/${TARGET_ALGO}/gI" "$pf" 2>/dev/null
done

# 4-3) PAM에 알고리즘 미지정 → yescrypt 추가
for pf in "${pam_no_algo_files[@]}"; do
  sed -i -E "/pam_unix\.so/s/(pam_unix\.so)/\1 ${TARGET_ALGO}/" "$pf" 2>/dev/null
done

# ========== STEP 5: Verify ==========
verify_ok=true
verify_detail=""

# login.defs 검증
new_method="$(awk '!/^[[:space:]]*#/ && $1=="ENCRYPT_METHOD"{print $2; exit}' "$LOGIN_DEFS" 2>/dev/null)"
if [[ "$new_method" != "SHA512" && "$new_method" != "SHA256" && "$new_method" != "YESCRYPT" ]]; then
  verify_ok=false
  verify_detail="login.defs ENCRYPT_METHOD=${new_method:-미설정}"
fi

# PAM 검증
for pf in "${PAM_FILES[@]}"; do
  [[ ! -f "$pf" ]] && continue
  if grep -v '^[[:space:]]*#' "$pf" 2>/dev/null \
      | grep -E 'pam_unix\.so' \
      | grep -Eiq "\b(${WEAK_ALGOS})\b"; then
    verify_ok=false
    verify_detail="${verify_detail:+$verify_detail; }${pf}에 여전히 취약 알고리즘"
  fi
done

if [[ "$verify_ok" == true ]]; then
  result_detail="ENCRYPT_METHOD=${new_method}, PAM ${TARGET_ALGO} 설정 완료 (이전: ${current_method:-미설정}"
  [[ ${#pam_vuln_files[@]} -gt 0 ]] && result_detail="${result_detail}, PAM 수정: $(IFS=','; echo "${pam_vuln_details[*]}")"
  [[ ${#pam_no_algo_files[@]} -gt 0 ]] && result_detail="${result_detail}, PAM 추가: $(IFS=','; printf '%s' "${pam_no_algo_files[*]}")"
  result_detail="${result_detail}). 기존 취약 해시 계정은 비밀번호 재설정 필요"
  printf "%s\n%s\n" "조치완료" "$result_detail"
  exit 0
fi

# ========== Rollback ==========
# login.defs 복원
cp -p "${BACKUP_DIR}/login_defs.bak" "$LOGIN_DEFS" 2>/dev/null

# PAM 파일 복원
while IFS='|' read -r type orig bak; do
  [[ "$type" != "PAM" ]] && continue
  [[ -f "$bak" ]] && cp -p "$bak" "$orig" 2>/dev/null
done < "$BACKUP_META"

# 롤백 완료 후 백업 파일 정리
rm -f "${BACKUP_DIR}/login_defs.bak" 2>/dev/null
while IFS='|' read -r type orig bak; do
  [[ "$type" != "PAM" ]] && continue
  rm -f "$bak" 2>/dev/null
done < "$BACKUP_META"
rm -f "$BACKUP_META" 2>/dev/null

printf "%s\n%s\n" "롤백완료" "검증 실패로 롤백 수행 (${verify_detail})"
