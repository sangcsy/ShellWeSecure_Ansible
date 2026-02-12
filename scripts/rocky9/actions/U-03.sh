#!/bin/bash

################################################################################
# 자동조치: U-03
# 항목명: 계정 잠금 임계값 설정
# 조치 내용:
#   1) /etc/security/faillock.conf에 deny=5 설정
#   2) authselect enable-feature with-faillock 실행 (PAM에 pam_faillock 활성화)
#
# 사용법: U-03.sh <MODE> <BACKUP_DIR>
#   MODE: "apply" | "dry-run"
#   BACKUP_DIR: 백업 저장 경로 (apply 모드 시)
#
# 출력 (2줄):
#   Line 1: ACTION_STATUS (조치완료|조치불필요|조치실패|롤백완료|DRY-RUN)
#   Line 2: ACTION_DETAIL (상세 설명)
################################################################################

MODE="${1:-dry-run}"
BACKUP_DIR="${2:-}"
FAILLOCK_CONF="/etc/security/faillock.conf"
REQUIRED_DENY=5

is_int() { [[ "$1" =~ ^-?[0-9]+$ ]]; }

get_conf_value() {
  local file="$1" key="$2"
  awk -v k="$key" '
    /^[[:space:]]*#/ {next}
    /^[[:space:]]*$/ {next}
    $1==k {
      gsub(/[[:space:]]*=[[:space:]]*/, "=", $0)
      split($0,a,"=")
      if (a[1]==k) { print a[2] }
    }
  ' "$file" 2>/dev/null | tail -n 1
}

# ========== STEP 1: Pre-check ==========
has_authselect=false
authselect_has_faillock=false
authselect_profile=""

if command -v authselect >/dev/null 2>&1; then
  has_authselect=true
  authselect_profile="$(authselect current 2>/dev/null | head -1)"
  if authselect current 2>/dev/null | grep -qE 'with-faillock'; then
    authselect_has_faillock=true
  fi
fi

faillock_conf_ok=false
current_deny=""
if [[ -f "$FAILLOCK_CONF" ]]; then
  current_deny="$(get_conf_value "$FAILLOCK_CONF" "deny")"
  if is_int "$current_deny" && [[ "$current_deny" -ge 1 && "$current_deny" -le 10 ]]; then
    faillock_conf_ok=true
  fi
fi

if [[ "$faillock_conf_ok" == true && "$authselect_has_faillock" == true ]]; then
  printf "%s\n%s\n" "조치불필요" "faillock.conf deny=${current_deny}, authselect with-faillock 활성 (이미 기준 충족)"
  exit 0
fi

# ========== STEP 2: Dry-run ==========
if [[ "$MODE" == "dry-run" ]]; then
  changes=""
  if [[ "$faillock_conf_ok" == false ]]; then
    changes="faillock.conf에 deny=${REQUIRED_DENY} 설정"
  fi
  if [[ "$has_authselect" == true && "$authselect_has_faillock" == false ]]; then
    changes="${changes:+$changes; }authselect enable-feature with-faillock"
  elif [[ "$has_authselect" == false ]]; then
    changes="${changes:+$changes; }authselect 미설치 - PAM 수동 확인 필요"
  fi
  printf "%s\n%s\n" "DRY-RUN" "변경 예정: ${changes} (현재: deny=${current_deny:-미설정}, faillock=${authselect_has_faillock})"
  exit 0
fi

# ========== STEP 3: Backup ==========
if [[ -z "$BACKUP_DIR" ]]; then
  printf "%s\n%s\n" "조치실패" "백업 디렉토리가 지정되지 않음"
  exit 0
fi

BACKUP_META="${BACKUP_DIR}/faillock.meta"
{
  echo "AUTHSELECT_HAD_FAILLOCK=${authselect_has_faillock}"
  echo "FAILLOCK_CONF_EXISTED=$([[ -f "$FAILLOCK_CONF" ]] && echo true || echo false)"
} > "$BACKUP_META"

if [[ -f "$FAILLOCK_CONF" ]]; then
  cp -p "$FAILLOCK_CONF" "${BACKUP_DIR}/faillock_conf.bak" 2>/dev/null
else
  echo "# FILE_NOT_EXISTED" > "${BACKUP_DIR}/faillock_conf.bak"
fi

# PAM 파일 백업 (authselect가 변경할 파일들)
if [[ "$has_authselect" == true && "$authselect_has_faillock" == false ]]; then
  for pf in /etc/pam.d/system-auth /etc/pam.d/password-auth; do
    if [[ -f "$pf" ]]; then
      bak_name="$(basename "$pf").bak"
      cp -p "$pf" "${BACKUP_DIR}/${bak_name}" 2>/dev/null
    fi
  done
fi

# ========== STEP 4: Apply fix ==========
# 4-1) faillock.conf 설정
if [[ "$faillock_conf_ok" == false ]]; then
  if [[ -f "$FAILLOCK_CONF" ]]; then
    if grep -qE '^[[:space:]]*#?[[:space:]]*deny' "$FAILLOCK_CONF"; then
      sed -i 's/^[[:space:]]*#\?[[:space:]]*deny[[:space:]]*=.*/deny = '"${REQUIRED_DENY}"'/' "$FAILLOCK_CONF"
    else
      echo "deny = ${REQUIRED_DENY}" >> "$FAILLOCK_CONF"
    fi
  else
    mkdir -p /etc/security 2>/dev/null
    cat > "$FAILLOCK_CONF" << EOF
# KISA U-03: 계정 잠금 임계값 설정 (자동조치 생성)
deny = ${REQUIRED_DENY}
unlock_time = 600
EOF
  fi
fi

# 4-2) authselect with-faillock 활성화
authselect_enabled=false
if [[ "$has_authselect" == true && "$authselect_has_faillock" == false ]]; then
  if authselect enable-feature with-faillock 2>/dev/null; then
    authselect_enabled=true
  else
    # --force 옵션으로 재시도 (수동 PAM 변경이 있는 경우)
    if authselect enable-feature with-faillock --force 2>/dev/null; then
      authselect_enabled=true
    fi
  fi
fi

echo "AUTHSELECT_ENABLED=${authselect_enabled}" >> "$BACKUP_META"

# ========== STEP 5: Verify ==========
new_deny="$(get_conf_value "$FAILLOCK_CONF" "deny")"
deny_ok=false
if is_int "$new_deny" && [[ "$new_deny" -ge 1 && "$new_deny" -le 10 ]]; then
  deny_ok=true
fi

new_authselect_faillock=false
if [[ "$has_authselect" == true ]]; then
  if authselect current 2>/dev/null | grep -qE 'with-faillock'; then
    new_authselect_faillock=true
  fi
fi

if [[ "$deny_ok" == true && ("$new_authselect_faillock" == true || "$has_authselect" == false) ]]; then
  detail="faillock.conf deny=${new_deny} 설정 완료 (이전: ${current_deny:-미설정})"
  if [[ "$authselect_enabled" == true ]]; then
    detail="${detail}, authselect with-faillock 활성화 완료"
  elif [[ "$authselect_has_faillock" == true ]]; then
    detail="${detail}, authselect with-faillock 기존 활성"
  elif [[ "$has_authselect" == false ]]; then
    detail="${detail}. 주의: authselect 미설치 - PAM에 pam_faillock 수동 설정 필요"
  fi
  printf "%s\n%s\n" "조치완료" "$detail"
  exit 0
fi

# ========== Rollback ==========
# authselect with-faillock 비활성화 (우리가 활성화한 경우만)
if [[ "$authselect_enabled" == true ]]; then
  authselect disable-feature with-faillock 2>/dev/null || \
    authselect disable-feature with-faillock --force 2>/dev/null
fi

# PAM 파일 복원
for pf in system-auth password-auth; do
  if [[ -f "${BACKUP_DIR}/${pf}.bak" ]]; then
    cp -p "${BACKUP_DIR}/${pf}.bak" "/etc/pam.d/${pf}" 2>/dev/null
  fi
done

# faillock.conf 복원
if grep -q "FILE_NOT_EXISTED" "${BACKUP_DIR}/faillock_conf.bak" 2>/dev/null; then
  rm -f "$FAILLOCK_CONF" 2>/dev/null
else
  cp -p "${BACKUP_DIR}/faillock_conf.bak" "$FAILLOCK_CONF" 2>/dev/null
fi

# 롤백 완료 후 백업 파일 정리
rm -f "${BACKUP_DIR}/faillock_conf.bak" "${BACKUP_DIR}/system-auth.bak" "${BACKUP_DIR}/password-auth.bak" "$BACKUP_META" 2>/dev/null

printf "%s\n%s\n" "롤백완료" "검증 실패로 롤백 수행 (deny=${new_deny:-확인불가}, faillock=${new_authselect_faillock})"
