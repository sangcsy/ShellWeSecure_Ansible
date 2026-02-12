#!/bin/bash

################################################################################
# 자동조치: U-12
# 항목명: 세션 종료 시간 설정
# 조치 내용: /etc/profile에 TMOUT=600 설정 추가
#
# 사용법: U-12.sh <MODE> <BACKUP_DIR>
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
TMOUT_VALUE=600

# TMOUT 추출 함수
extract_last_tmout() {
  local f="$1"
  awk '
    /^[[:space:]]*#/ { next }
    {
      if ($0 ~ /(^|[[:space:]])(export[[:space:]]+)?TMOUT[[:space:]]*=[[:space:]]*[0-9]+([[:space:]]|;|$)/) {
        match($0, /TMOUT[[:space:]]*=[[:space:]]*[0-9]+/)
        s = substr($0, RSTART, RLENGTH)
        gsub(/[^0-9]/, "", s)
        last = s
      }
    }
    END { if (last != "") print last }
  ' "$f" 2>/dev/null
}

# ========== STEP 1: Pre-check ==========
if [[ ! -f "$TARGET" ]]; then
  printf "%s\n%s\n" "조치실패" "/etc/profile 파일이 존재하지 않음"
  exit 0
fi

current_tmout="$(extract_last_tmout "$TARGET")"

# /etc/profile.d/*.sh에서도 확인
profile_d_tmout=""
if [[ -d /etc/profile.d ]]; then
  for f in /etc/profile.d/*.sh; do
    [[ -f "$f" ]] || continue
    v="$(extract_last_tmout "$f")"
    [[ -n "$v" ]] && profile_d_tmout="$v (${f})"
  done
fi

if [[ -n "$current_tmout" && "$current_tmout" -gt 0 && "$current_tmout" -le 600 ]]; then
  printf "%s\n%s\n" "조치불필요" "TMOUT=${current_tmout} (이미 기준 충족, /etc/profile)"
  exit 0
fi

if [[ -z "$current_tmout" && -n "$profile_d_tmout" ]]; then
  printf "%s\n%s\n" "조치불필요" "TMOUT=${profile_d_tmout} (profile.d에서 설정됨)"
  exit 0
fi

# ========== STEP 2: Dry-run ==========
if [[ "$MODE" == "dry-run" ]]; then
  if [[ -n "$current_tmout" ]]; then
    printf "%s\n%s\n" "DRY-RUN" "변경 예정: /etc/profile의 TMOUT=${current_tmout} -> TMOUT=${TMOUT_VALUE}"
  else
    printf "%s\n%s\n" "DRY-RUN" "변경 예정: /etc/profile에 TMOUT=${TMOUT_VALUE}; export TMOUT 추가"
  fi
  exit 0
fi

# ========== STEP 3: Backup ==========
if [[ -z "$BACKUP_DIR" ]]; then
  printf "%s\n%s\n" "조치실패" "백업 디렉토리가 지정되지 않음"
  exit 0
fi

BACKUP_FILE="${BACKUP_DIR}/etc_profile.bak"
cp -p "$TARGET" "$BACKUP_FILE" 2>/dev/null

if [[ ! -f "$BACKUP_FILE" ]]; then
  printf "%s\n%s\n" "조치실패" "/etc/profile 백업 실패"
  exit 0
fi

# ========== STEP 4: Apply fix ==========
if [[ -n "$current_tmout" ]]; then
  # 기존 TMOUT 설정을 수정
  sed -i 's/^\([[:space:]]*\)\(export[[:space:]]\+\)\?TMOUT[[:space:]]*=[[:space:]]*[0-9]\+/\1TMOUT='"${TMOUT_VALUE}"'/' "$TARGET"
  # export TMOUT이 없으면 추가 확인
  if ! grep -qE '^[[:space:]]*export[[:space:]]+TMOUT' "$TARGET"; then
    sed -i '/^[[:space:]]*TMOUT[[:space:]]*='"${TMOUT_VALUE}"'/a export TMOUT' "$TARGET"
  fi
else
  # 새로 추가
  cat >> "$TARGET" << EOF

# KISA U-12: Session Timeout (자동조치 추가)
TMOUT=${TMOUT_VALUE}
export TMOUT
EOF
fi

# ========== STEP 5: Verify ==========
new_tmout="$(extract_last_tmout "$TARGET")"

if [[ -n "$new_tmout" && "$new_tmout" -gt 0 && "$new_tmout" -le 600 ]]; then
  # 조치 완료 후 백업 파일 정리
  rm -f "$BACKUP_FILE" 2>/dev/null
  printf "%s\n%s\n" "조치완료" "TMOUT=${new_tmout} 설정 완료 (이전: ${current_tmout:-미설정})"
  exit 0
fi

# ========== Rollback ==========
cp -p "$BACKUP_FILE" "$TARGET" 2>/dev/null
# 롤백 완료 후 백업 파일 정리
rm -f "$BACKUP_FILE" 2>/dev/null
printf "%s\n%s\n" "롤백완료" "검증 실패로 롤백 수행 (TMOUT=${new_tmout:-확인불가})"
