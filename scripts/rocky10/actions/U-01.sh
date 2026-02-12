#!/bin/bash

################################################################################
# 자동조치: U-01
# 항목명: root 계정 원격 접속 제한
# 조치 내용: sshd_config 및 sshd_config.d에서 PermitRootLogin no 설정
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
SSHD_CONFIG_DIR="/etc/ssh/sshd_config.d"

# ========== STEP 1: Pre-check ==========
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

# 현재 유효 설정 확인 (sshd -T는 모든 설정 파일을 종합)
permit_root_login=""
if command -v sshd >/dev/null 2>&1; then
  permit_root_login="$(sshd -T 2>/dev/null | awk '$1=="permitrootlogin"{print $2; exit}')"
fi

# sshd -T 실패 시 파일에서 직접 파싱 (.d 파일이 우선순위 높음)
if [[ -z "$permit_root_login" ]]; then
  if [[ -d "$SSHD_CONFIG_DIR" ]]; then
    for f in "$SSHD_CONFIG_DIR"/*.conf; do
      [[ ! -f "$f" ]] && continue
      val="$(awk '/^[[:space:]]*#/{next} /^[[:space:]]*PermitRootLogin/{print $2; exit}' "$f" 2>/dev/null)"
      [[ -n "$val" ]] && permit_root_login="$val"
    done
  fi
  if [[ -z "$permit_root_login" ]]; then
    permit_root_login="$(awk '/^[[:space:]]*#/{next} /^[[:space:]]*PermitRootLogin/{print $2; exit}' "$SSHD_CONFIG" 2>/dev/null)"
  fi
fi

prl="$(echo "$permit_root_login" | tr '[:upper:]' '[:lower:]')"

if [[ "$prl" == "no" ]]; then
  printf "%s\n%s\n" "조치불필요" "PermitRootLogin=no (이미 기준 충족)"
  exit 0
fi

# PermitRootLogin 설정이 있는 파일 목록 수집 (.d 파일 + 메인 config)
files_with_prl=()
if [[ -d "$SSHD_CONFIG_DIR" ]]; then
  for f in "$SSHD_CONFIG_DIR"/*.conf; do
    [[ ! -f "$f" ]] && continue
    if grep -qE '^[[:space:]]*PermitRootLogin' "$f" 2>/dev/null; then
      files_with_prl+=("$f")
    fi
  done
fi
if grep -qE '^[[:space:]]*#?[[:space:]]*PermitRootLogin' "$SSHD_CONFIG" 2>/dev/null; then
  files_with_prl+=("$SSHD_CONFIG")
fi

# ========== STEP 2: Dry-run ==========
if [[ "$MODE" == "dry-run" ]]; then
  if [[ ${#files_with_prl[@]} -gt 0 ]]; then
    file_list=$(printf '%s, ' "${files_with_prl[@]}")
    printf "%s\n%s\n" "DRY-RUN" "변경 예정: PermitRootLogin no 설정 (현재: ${permit_root_login:-미설정}, 대상: ${file_list%, })"
  else
    printf "%s\n%s\n" "DRY-RUN" "변경 예정: ${SSHD_CONFIG}에 PermitRootLogin no 추가 (현재: ${permit_root_login:-미설정})"
  fi
  exit 0
fi

# ========== STEP 3: Backup ==========
if [[ -z "$BACKUP_DIR" ]]; then
  printf "%s\n%s\n" "조치실패" "백업 디렉토리가 지정되지 않음"
  exit 0
fi

BACKUP_META="${BACKUP_DIR}/u01_sshd.meta"
> "$BACKUP_META"

backup_ok=true
if [[ ${#files_with_prl[@]} -gt 0 ]]; then
  for f in "${files_with_prl[@]}"; do
    bak_name="$(echo "$f" | tr '/' '_').bak"
    cp -p "$f" "${BACKUP_DIR}/${bak_name}" 2>/dev/null
    if [[ -f "${BACKUP_DIR}/${bak_name}" ]]; then
      echo "${f}|${BACKUP_DIR}/${bak_name}" >> "$BACKUP_META"
    else
      backup_ok=false
    fi
  done
else
  cp -p "$SSHD_CONFIG" "${BACKUP_DIR}/sshd_config.bak" 2>/dev/null
  if [[ -f "${BACKUP_DIR}/sshd_config.bak" ]]; then
    echo "${SSHD_CONFIG}|${BACKUP_DIR}/sshd_config.bak" >> "$BACKUP_META"
  else
    backup_ok=false
  fi
fi

if [[ "$backup_ok" == false ]]; then
  printf "%s\n%s\n" "조치실패" "sshd 설정 파일 백업 실패"
  exit 0
fi

# ========== STEP 4: Apply fix ==========
modified_files=()
for f in "${files_with_prl[@]}"; do
  if [[ "$f" == "$SSHD_CONFIG" ]]; then
    sed -i 's/^[[:space:]]*#\?[[:space:]]*PermitRootLogin.*/PermitRootLogin no/' "$f"
  else
    sed -i 's/^[[:space:]]*PermitRootLogin.*/PermitRootLogin no/' "$f"
  fi
  modified_files+=("$f")
done

# 어디에도 설정이 없었으면 메인 config에 추가
if [[ ${#files_with_prl[@]} -eq 0 ]]; then
  echo "PermitRootLogin no" >> "$SSHD_CONFIG"
  modified_files+=("$SSHD_CONFIG")
fi

# ========== STEP 5: Verify ==========
if command -v sshd >/dev/null 2>&1; then
  if ! sshd -t 2>/dev/null; then
    while IFS='|' read -r orig bak; do
      [[ -f "$bak" ]] && cp -p "$bak" "$orig" 2>/dev/null
    done < "$BACKUP_META"
    while IFS='|' read -r orig bak; do
      rm -f "$bak" 2>/dev/null
    done < "$BACKUP_META"
    rm -f "$BACKUP_META" 2>/dev/null
    printf "%s\n%s\n" "롤백완료" "sshd_config 문법 오류 감지, 원본 복원 완료"
    exit 0
  fi
fi

new_prl=""
if command -v sshd >/dev/null 2>&1; then
  new_prl="$(sshd -T 2>/dev/null | awk '$1=="permitrootlogin"{print $2; exit}')"
fi

if [[ -z "$new_prl" ]]; then
  if [[ -d "$SSHD_CONFIG_DIR" ]]; then
    for f in "$SSHD_CONFIG_DIR"/*.conf; do
      [[ ! -f "$f" ]] && continue
      val="$(awk '/^[[:space:]]*#/{next} /^[[:space:]]*PermitRootLogin/{print $2; exit}' "$f" 2>/dev/null)"
      [[ -n "$val" ]] && new_prl="$val"
    done
  fi
  if [[ -z "$new_prl" ]]; then
    new_prl="$(awk '/^[[:space:]]*#/{next} /^[[:space:]]*PermitRootLogin/{print $2; exit}' "$SSHD_CONFIG" 2>/dev/null)"
  fi
fi

new_prl_lower="$(echo "$new_prl" | tr '[:upper:]' '[:lower:]')"

if [[ "$new_prl_lower" == "no" ]]; then
  file_list=$(printf '%s, ' "${modified_files[@]}")
  printf "%s\n%s\n" "조치완료" "PermitRootLogin no 설정 완료 (이전: ${permit_root_login:-미설정}, 수정: ${file_list%, })"
  exit 0
fi

# ========== Rollback ==========
while IFS='|' read -r orig bak; do
  [[ -f "$bak" ]] && cp -p "$bak" "$orig" 2>/dev/null
done < "$BACKUP_META"

while IFS='|' read -r orig bak; do
  rm -f "$bak" 2>/dev/null
done < "$BACKUP_META"
rm -f "$BACKUP_META" 2>/dev/null

printf "%s\n%s\n" "롤백완료" "검증 실패로 롤백 수행 (PermitRootLogin=${new_prl})"
