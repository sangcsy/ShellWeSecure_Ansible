#!/bin/bash

################################################################################
# 자동조치: U-03
# 항목명: 계정 잠금 임계값 설정
# 조치 내용: /etc/security/faillock.conf에 deny=5 설정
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
# authselect with-faillock 확인
authselect_has_faillock=0
if command -v authselect >/dev/null 2>&1; then
  if authselect current 2>/dev/null | grep -qE 'with-faillock'; then
    authselect_has_faillock=1
  fi
fi

if [[ -f "$FAILLOCK_CONF" ]]; then
  current_deny="$(get_conf_value "$FAILLOCK_CONF" "deny")"
  if is_int "$current_deny" && [[ "$current_deny" -ge 1 && "$current_deny" -le 10 ]]; then
    if [[ "$authselect_has_faillock" -eq 1 ]]; then
      printf "%s\n%s\n" "조치불필요" "faillock.conf deny=${current_deny} (이미 기준 충족, authselect with-faillock 활성)"
      exit 0
    fi
  fi
fi

# ========== STEP 2: Dry-run ==========
if [[ "$MODE" == "dry-run" ]]; then
  changes="faillock.conf에 deny=${REQUIRED_DENY} 설정"
  [[ "$authselect_has_faillock" -eq 0 ]] && changes="${changes}; authselect with-faillock 활성화 필요 (수동 확인)"
  printf "%s\n%s\n" "DRY-RUN" "변경 예정: ${changes} (현재: deny=${current_deny:-미설정})"
  exit 0
fi

# ========== STEP 3: Backup ==========
if [[ -z "$BACKUP_DIR" ]]; then
  printf "%s\n%s\n" "조치실패" "백업 디렉토리가 지정되지 않음"
  exit 0
fi

BACKUP_FILE="${BACKUP_DIR}/faillock_conf.bak"
if [[ -f "$FAILLOCK_CONF" ]]; then
  cp -p "$FAILLOCK_CONF" "$BACKUP_FILE" 2>/dev/null
else
  echo "# FILE_NOT_EXISTED" > "$BACKUP_FILE"
fi

if [[ ! -f "$BACKUP_FILE" ]]; then
  printf "%s\n%s\n" "조치실패" "백업 파일 생성 실패"
  exit 0
fi

# ========== STEP 4: Apply fix ==========
if [[ -f "$FAILLOCK_CONF" ]]; then
  if grep -qE '^[[:space:]]*#?[[:space:]]*deny' "$FAILLOCK_CONF"; then
    sed -i 's/^[[:space:]]*#\?[[:space:]]*deny[[:space:]]*=.*/deny = '"${REQUIRED_DENY}"'/' "$FAILLOCK_CONF"
  else
    echo "deny = ${REQUIRED_DENY}" >> "$FAILLOCK_CONF"
  fi
else
  # faillock.conf가 없으면 생성
  mkdir -p /etc/security 2>/dev/null
  cat > "$FAILLOCK_CONF" << EOF
# KISA U-03: 계정 잠금 임계값 설정 (자동조치 생성)
deny = ${REQUIRED_DENY}
unlock_time = 600
EOF
fi

# ========== STEP 5: Verify ==========
new_deny="$(get_conf_value "$FAILLOCK_CONF" "deny")"

if is_int "$new_deny" && [[ "$new_deny" -ge 1 && "$new_deny" -le 10 ]]; then
  extra_msg=""
  if [[ "$authselect_has_faillock" -eq 0 ]]; then
    extra_msg=". 주의: authselect with-faillock 미활성 - 수동 활성화 필요"
  fi
  # 조치 완료 후 백업 파일 정리
  rm -f "$BACKUP_FILE" 2>/dev/null
  printf "%s\n%s\n" "조치완료" "faillock.conf deny=${new_deny} 설정 완료 (이전: ${current_deny:-미설정})${extra_msg}"
  exit 0
fi

# ========== Rollback ==========
if grep -q "FILE_NOT_EXISTED" "$BACKUP_FILE" 2>/dev/null; then
  rm -f "$FAILLOCK_CONF" 2>/dev/null
else
  cp -p "$BACKUP_FILE" "$FAILLOCK_CONF" 2>/dev/null
fi
# 롤백 완료 후 백업 파일 정리
rm -f "$BACKUP_FILE" 2>/dev/null
printf "%s\n%s\n" "롤백완료" "검증 실패로 롤백 수행 (deny=${new_deny:-확인불가})"
