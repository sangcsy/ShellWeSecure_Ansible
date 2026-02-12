#!/bin/bash

################################################################################
# 자동조치: U-34
# 항목명: Finger 서비스 비활성화
# 조치 내용: finger 서비스 중지 및 자동시작 비활성화 (disable → mask 순차 시도)
#
# 사용법: U-34.sh <MODE> <BACKUP_DIR>
#   MODE: "apply" | "dry-run"
#   BACKUP_DIR: 백업 저장 경로 (apply 모드 시)
#
# 출력 (2줄):
#   Line 1: ACTION_STATUS (조치완료|조치불필요|조치실패|롤백완료|DRY-RUN)
#   Line 2: ACTION_DETAIL (상세 설명)
################################################################################

MODE="${1:-dry-run}"
BACKUP_DIR="${2:-}"

# ========== STEP 1: Pre-check ==========
finger_running=()
finger_enabled=()
xinetd_finger=""

# systemd 서비스 확인
if command -v systemctl >/dev/null 2>&1; then
  for svc in finger cfingerd finger-server finger@; do
    if systemctl is-active --quiet "${svc}.service" 2>/dev/null; then
      finger_running+=("${svc}.service")
    fi
    if systemctl is-enabled --quiet "${svc}.service" 2>/dev/null; then
      finger_enabled+=("${svc}.service")
    fi
    if systemctl is-active --quiet "${svc}.socket" 2>/dev/null; then
      finger_running+=("${svc}.socket")
    fi
    if systemctl is-enabled --quiet "${svc}.socket" 2>/dev/null; then
      finger_enabled+=("${svc}.socket")
    fi
  done
fi

# xinetd 설정 확인
if [[ -f /etc/xinetd.d/finger ]]; then
  active_config=$(grep -Ev '^[[:space:]]*#' /etc/xinetd.d/finger 2>/dev/null)
  if [[ -n "$active_config" ]]; then
    if ! echo "$active_config" | grep -Eiq '^[[:space:]]*disable[[:space:]]*=[[:space:]]*yes'; then
      xinetd_finger="/etc/xinetd.d/finger"
    fi
  fi
fi

# 프로세스 확인
finger_proc=""
if command -v ps >/dev/null 2>&1; then
  finger_proc=$(ps -eo comm,args 2>/dev/null | grep -v grep | grep -E 'in\.fingerd|cfingerd|fingerd' | head -1)
fi

if [[ ${#finger_running[@]} -eq 0 && ${#finger_enabled[@]} -eq 0 && -z "$xinetd_finger" && -z "$finger_proc" ]]; then
  printf "%s\n%s\n" "조치불필요" "Finger 서비스 비활성화 상태 (서비스/프로세스/xinetd 미검출)"
  exit 0
fi

# ========== STEP 2: Dry-run ==========
if [[ "$MODE" == "dry-run" ]]; then
  changes=""
  for svc in "${finger_running[@]}"; do
    changes="${changes:+$changes; }systemctl stop ${svc}"
  done
  for svc in "${finger_enabled[@]}"; do
    changes="${changes:+$changes; }systemctl disable/mask ${svc}"
  done
  [[ -n "$xinetd_finger" ]] && changes="${changes:+$changes; }${xinetd_finger}에 disable=yes 설정"
  [[ -n "$finger_proc" ]] && changes="${changes:+$changes; }finger 프로세스 종료"
  printf "%s\n%s\n" "DRY-RUN" "변경 예정: ${changes}"
  exit 0
fi

# ========== STEP 3: Backup ==========
if [[ -z "$BACKUP_DIR" ]]; then
  printf "%s\n%s\n" "조치실패" "백업 디렉토리가 지정되지 않음"
  exit 0
fi

BACKUP_FILE="${BACKUP_DIR}/finger_service.meta"
{
  echo "RUNNING_SERVICES=$(IFS=','; echo "${finger_running[*]}")"
  echo "ENABLED_SERVICES=$(IFS=','; echo "${finger_enabled[*]}")"
  echo "XINETD_FINGER=${xinetd_finger}"
} > "$BACKUP_FILE"

if [[ -n "$xinetd_finger" ]]; then
  cp -p "$xinetd_finger" "${BACKUP_DIR}/xinetd_finger.bak" 2>/dev/null
fi

# ========== STEP 4: Apply fix ==========
masked_services=()

# systemd 서비스 중지
for svc in "${finger_running[@]}"; do
  systemctl stop "$svc" 2>/dev/null
done

# systemd 서비스 비활성화 (disable → mask)
for svc in "${finger_enabled[@]}"; do
  systemctl disable "$svc" 2>/dev/null
  if systemctl is-enabled --quiet "$svc" 2>/dev/null; then
    systemctl mask "$svc" 2>/dev/null
    masked_services+=("$svc")
  fi
done

echo "MASKED_SERVICES=$(IFS=','; echo "${masked_services[*]}")" >> "$BACKUP_FILE"

# xinetd 설정에 disable = yes 추가
if [[ -n "$xinetd_finger" ]]; then
  if grep -Eiq '^[[:space:]]*disable' "$xinetd_finger"; then
    sed -i 's/^[[:space:]]*disable[[:space:]]*=.*/\tdisable = yes/' "$xinetd_finger" 2>/dev/null
  else
    sed -i '/^{/a\\tdisable = yes' "$xinetd_finger" 2>/dev/null
  fi
  systemctl reload xinetd 2>/dev/null || systemctl restart xinetd 2>/dev/null
fi

# 잔여 프로세스 종료
if [[ -n "$finger_proc" ]]; then
  pkill -f 'in\.fingerd|cfingerd|fingerd' 2>/dev/null
fi

# ========== STEP 5: Verify ==========
still_running=false
still_enabled=false
xinetd_still_active=false

if command -v systemctl >/dev/null 2>&1; then
  for svc in finger cfingerd finger-server finger@; do
    systemctl is-active --quiet "${svc}.service" 2>/dev/null && still_running=true
    systemctl is-active --quiet "${svc}.socket" 2>/dev/null && still_running=true
    systemctl is-enabled --quiet "${svc}.service" 2>/dev/null && still_enabled=true
    systemctl is-enabled --quiet "${svc}.socket" 2>/dev/null && still_enabled=true
  done
fi

if [[ -n "$xinetd_finger" && -f "$xinetd_finger" ]]; then
  if ! grep -Eiv '^[[:space:]]*#' "$xinetd_finger" | grep -Eiq '^[[:space:]]*disable[[:space:]]*=[[:space:]]*yes'; then
    xinetd_still_active=true
  fi
fi

if [[ "$still_running" == false && "$still_enabled" == false && "$xinetd_still_active" == false ]]; then
  method="disable"
  [[ ${#masked_services[@]} -gt 0 ]] && method="mask"
  printf "%s\n%s\n" "조치완료" "Finger 서비스 중지 및 비활성화 완료 (${method})"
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
if [[ -f "${BACKUP_DIR}/xinetd_finger.bak" ]]; then
  cp -p "${BACKUP_DIR}/xinetd_finger.bak" "$xinetd_finger" 2>/dev/null
  systemctl reload xinetd 2>/dev/null || systemctl restart xinetd 2>/dev/null
fi

# 롤백 완료 후 백업 파일 정리
rm -f "$BACKUP_FILE" "${BACKUP_DIR}/xinetd_finger.bak" 2>/dev/null

printf "%s\n%s\n" "롤백완료" "검증 실패로 롤백 수행 (running=${still_running}, enabled=${still_enabled}, xinetd=${xinetd_still_active})"
