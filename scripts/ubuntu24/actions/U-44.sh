#!/bin/bash

################################################################################
# 자동조치: U-44
# 항목명: tftp, talk 서비스 비활성화
# 조치 내용: tftp, talk, ntalk 서비스 중지 및 자동시작 비활성화
#           (disable → mask 순차 시도, systemd/xinetd 모두 대응)
#
# 사용법: U-44.sh <MODE> <BACKUP_DIR>
#   MODE: "apply" | "dry-run"
#   BACKUP_DIR: 백업 저장 경로 (apply 모드 시)
#
# 출력 (2줄):
#   Line 1: ACTION_STATUS (조치완료|조치불필요|조치실패|롤백완료|DRY-RUN)
#   Line 2: ACTION_DETAIL (상세 설명)
################################################################################

MODE="${1:-dry-run}"
BACKUP_DIR="${2:-}"

# 대상 서비스 목록
TARGET_SERVICES=(tftp tftp-server atftp talk ntalk)
XINETD_DIR="/etc/xinetd.d"

# ========== STEP 1: Pre-check ==========
svc_running=()
svc_enabled=()
xinetd_active=()

# systemd 서비스/소켓 확인
if command -v systemctl >/dev/null 2>&1; then
  for svc in "${TARGET_SERVICES[@]}"; do
    if systemctl is-active --quiet "${svc}.service" 2>/dev/null; then
      svc_running+=("${svc}.service")
    fi
    if systemctl is-enabled --quiet "${svc}.service" 2>/dev/null; then
      svc_enabled+=("${svc}.service")
    fi
    if systemctl is-active --quiet "${svc}.socket" 2>/dev/null; then
      svc_running+=("${svc}.socket")
    fi
    if systemctl is-enabled --quiet "${svc}.socket" 2>/dev/null; then
      svc_enabled+=("${svc}.socket")
    fi
  done
fi

# xinetd 설정 확인
if [[ -d "$XINETD_DIR" ]]; then
  for keyword in tftp talk ntalk atftp; do
    f="${XINETD_DIR}/${keyword}"
    if [[ -f "$f" ]]; then
      active_config=$(grep -Ev '^[[:space:]]*#' "$f" 2>/dev/null)
      [[ -z "$active_config" ]] && continue
      if ! echo "$active_config" | grep -Eiq '^[[:space:]]*disable[[:space:]]*=[[:space:]]*yes'; then
        xinetd_active+=("$f")
      fi
    fi
  done
fi

if [[ ${#svc_running[@]} -eq 0 && ${#svc_enabled[@]} -eq 0 && ${#xinetd_active[@]} -eq 0 ]]; then
  printf "%s\n%s\n" "조치불필요" "tftp/talk/ntalk 서비스 비활성화 상태"
  exit 0
fi

# ========== STEP 2: Dry-run ==========
if [[ "$MODE" == "dry-run" ]]; then
  changes=""
  for svc in "${svc_running[@]}"; do
    changes="${changes:+$changes; }systemctl stop ${svc}"
  done
  for svc in "${svc_enabled[@]}"; do
    changes="${changes:+$changes; }systemctl disable/mask ${svc}"
  done
  for f in "${xinetd_active[@]}"; do
    changes="${changes:+$changes; }${f}에 disable=yes 설정"
  done
  printf "%s\n%s\n" "DRY-RUN" "변경 예정: ${changes}"
  exit 0
fi

# ========== STEP 3: Backup ==========
if [[ -z "$BACKUP_DIR" ]]; then
  printf "%s\n%s\n" "조치실패" "백업 디렉토리가 지정되지 않음"
  exit 0
fi

BACKUP_FILE="${BACKUP_DIR}/tftp_talk_service.meta"
{
  echo "RUNNING_SERVICES=$(IFS=','; echo "${svc_running[*]}")"
  echo "ENABLED_SERVICES=$(IFS=','; echo "${svc_enabled[*]}")"
  echo "XINETD_ACTIVE=$(IFS=','; echo "${xinetd_active[*]}")"
} > "$BACKUP_FILE"

# xinetd 설정 파일 백업
for f in "${xinetd_active[@]}"; do
  fname="$(basename "$f")"
  cp -p "$f" "${BACKUP_DIR}/xinetd_${fname}.bak" 2>/dev/null
done

# ========== STEP 4: Apply fix ==========
masked_services=()

# systemd 서비스 중지
for svc in "${svc_running[@]}"; do
  systemctl stop "$svc" 2>/dev/null
done

# systemd 서비스 비활성화 (disable → mask)
for svc in "${svc_enabled[@]}"; do
  systemctl disable "$svc" 2>/dev/null
  if systemctl is-enabled --quiet "$svc" 2>/dev/null; then
    systemctl mask "$svc" 2>/dev/null
    masked_services+=("$svc")
  fi
done

echo "MASKED_SERVICES=$(IFS=','; echo "${masked_services[*]}")" >> "$BACKUP_FILE"

# xinetd 설정에 disable = yes 적용
xinetd_changed=false
for f in "${xinetd_active[@]}"; do
  if grep -Eiq '^[[:space:]]*disable' "$f"; then
    sed -i 's/^[[:space:]]*disable[[:space:]]*=.*/\tdisable = yes/' "$f" 2>/dev/null
  else
    sed -i '/^{/a\\tdisable = yes' "$f" 2>/dev/null
  fi
  xinetd_changed=true
done

if [[ "$xinetd_changed" == true ]]; then
  systemctl reload xinetd 2>/dev/null || systemctl restart xinetd 2>/dev/null
fi

# ========== STEP 5: Verify ==========
still_running=false
still_enabled=false
xinetd_still_active=false

if command -v systemctl >/dev/null 2>&1; then
  for svc in "${TARGET_SERVICES[@]}"; do
    systemctl is-active --quiet "${svc}.service" 2>/dev/null && still_running=true
    systemctl is-active --quiet "${svc}.socket" 2>/dev/null && still_running=true
    systemctl is-enabled --quiet "${svc}.service" 2>/dev/null && still_enabled=true
    systemctl is-enabled --quiet "${svc}.socket" 2>/dev/null && still_enabled=true
  done
fi

if [[ -d "$XINETD_DIR" ]]; then
  for keyword in tftp talk ntalk atftp; do
    f="${XINETD_DIR}/${keyword}"
    if [[ -f "$f" ]]; then
      active_config=$(grep -Ev '^[[:space:]]*#' "$f" 2>/dev/null)
      [[ -z "$active_config" ]] && continue
      if ! echo "$active_config" | grep -Eiq '^[[:space:]]*disable[[:space:]]*=[[:space:]]*yes'; then
        xinetd_still_active=true
      fi
    fi
  done
fi

if [[ "$still_running" == false && "$still_enabled" == false && "$xinetd_still_active" == false ]]; then
  method="disable"
  [[ ${#masked_services[@]} -gt 0 ]] && method="mask"
  detail="tftp/talk/ntalk 서비스 중지 및 비활성화 완료 (${method})"
  [[ ${#svc_running[@]} -gt 0 ]] && detail="${detail} (중지: $(IFS=','; echo "${svc_running[*]}"))"
  printf "%s\n%s\n" "조치완료" "$detail"
  exit 0
fi

# ========== Rollback ==========
# mask 해제
for svc in "${masked_services[@]}"; do
  [[ -n "$svc" ]] && systemctl unmask "$svc" 2>/dev/null
done

# systemd 서비스 복원
IFS=',' read -ra prev_enabled <<< "$(grep '^ENABLED_SERVICES=' "$BACKUP_FILE" | cut -d= -f2-)"
for svc in "${prev_enabled[@]}"; do
  [[ -n "$svc" ]] && systemctl enable "$svc" 2>/dev/null
done

IFS=',' read -ra prev_running <<< "$(grep '^RUNNING_SERVICES=' "$BACKUP_FILE" | cut -d= -f2-)"
for svc in "${prev_running[@]}"; do
  [[ -n "$svc" ]] && systemctl start "$svc" 2>/dev/null
done

# xinetd 설정 복원
for f in "${xinetd_active[@]}"; do
  fname="$(basename "$f")"
  if [[ -f "${BACKUP_DIR}/xinetd_${fname}.bak" ]]; then
    cp -p "${BACKUP_DIR}/xinetd_${fname}.bak" "$f" 2>/dev/null
  fi
done

if [[ "$xinetd_changed" == true ]]; then
  systemctl reload xinetd 2>/dev/null || systemctl restart xinetd 2>/dev/null
fi

# 롤백 완료 후 백업 파일 정리
rm -f "$BACKUP_FILE" 2>/dev/null
for f in "${xinetd_active[@]}"; do
  fname="$(basename "$f")"
  rm -f "${BACKUP_DIR}/xinetd_${fname}.bak" 2>/dev/null
done

printf "%s\n%s\n" "롤백완료" "검증 실패로 롤백 수행 (running=${still_running}, enabled=${still_enabled}, xinetd=${xinetd_still_active})"
