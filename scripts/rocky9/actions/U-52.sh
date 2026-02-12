#!/bin/bash

################################################################################
# 자동조치: U-52
# 항목명: Telnet 서비스 비활성화
# 조치 내용: telnet 서비스/소켓 중지 및 비활성화 (disable → mask 순차 시도)
#
# 사용법: U-52.sh <MODE> <BACKUP_DIR>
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
is_running=false
reasons=()
services_to_stop=()

# systemd 점검
check_systemd_service() {
  local svc=$1
  local active_state enabled_state
  active_state=$(systemctl is-active "$svc" 2>/dev/null || echo "inactive")
  enabled_state=$(systemctl is-enabled "$svc" 2>/dev/null || echo "disabled")

  if [[ "$active_state" == "active" ]]; then
    is_running=true
    reasons+=("${svc}: 실행 중")
    services_to_stop+=("${svc}:active")
  elif [[ "$enabled_state" =~ ^(enabled|static)$ ]]; then
    is_running=true
    reasons+=("${svc}: 자동실행 설정됨(${enabled_state})")
    services_to_stop+=("${svc}:enabled")
  fi
}

check_systemd_service "telnet.socket"
check_systemd_service "telnet.service"

# xinetd 점검
xinetd_vuln=false
if [[ -f /etc/xinetd.d/telnet ]]; then
  if grep -vE '^[[:space:]]*#' /etc/xinetd.d/telnet | grep -q "disable[[:space:]]*=[[:space:]]*no"; then
    is_running=true
    xinetd_vuln=true
    reasons+=("xinetd:telnet 활성화됨")
  fi
fi

if [[ "$is_running" == false ]]; then
  printf "%s\n%s\n" "조치불필요" "Telnet 서비스 비활성화 상태"
  exit 0
fi

# ========== STEP 2: Dry-run ==========
if [[ "$MODE" == "dry-run" ]]; then
  detail="$(IFS='; '; echo "${reasons[*]}")"
  printf "%s\n%s\n" "DRY-RUN" "변경 예정: ${detail} -> 중지 및 disable/mask"
  exit 0
fi

# ========== STEP 3: Backup (서비스 상태 기록) ==========
if [[ -z "$BACKUP_DIR" ]]; then
  printf "%s\n%s\n" "조치실패" "백업 디렉토리가 지정되지 않음"
  exit 0
fi

BACKUP_FILE="${BACKUP_DIR}/telnet_service.meta"
> "$BACKUP_FILE"

for svc_info in "${services_to_stop[@]}"; do
  echo "SYSTEMD|${svc_info}" >> "$BACKUP_FILE"
done

if [[ "$xinetd_vuln" == true ]]; then
  cp -p /etc/xinetd.d/telnet "${BACKUP_DIR}/xinetd_telnet.bak" 2>/dev/null
  echo "XINETD|/etc/xinetd.d/telnet" >> "$BACKUP_FILE"
fi

# ========== STEP 4: Apply fix ==========
masked_services=()

for svc_info in "${services_to_stop[@]}"; do
  svc="${svc_info%%:*}"
  state="${svc_info#*:}"
  [[ "$state" == "active" ]] && systemctl stop "$svc" 2>/dev/null
  systemctl disable "$svc" 2>/dev/null
  # disable 후에도 enabled면 mask 시도 (systemd preset 대응)
  if systemctl is-enabled --quiet "$svc" 2>/dev/null; then
    systemctl mask "$svc" 2>/dev/null
    masked_services+=("$svc")
  fi
done

echo "MASKED|$(IFS=','; echo "${masked_services[*]}")" >> "$BACKUP_FILE"

if [[ "$xinetd_vuln" == true ]]; then
  sed -i 's/disable[[:space:]]*=[[:space:]]*no/disable = yes/' /etc/xinetd.d/telnet 2>/dev/null
fi

# ========== STEP 5: Verify ==========
still_vuln=false

for svc in telnet.socket telnet.service; do
  active_state=$(systemctl is-active "$svc" 2>/dev/null || echo "inactive")
  enabled_state=$(systemctl is-enabled "$svc" 2>/dev/null || echo "disabled")
  [[ "$active_state" == "active" ]] && still_vuln=true
  [[ "$enabled_state" =~ ^(enabled|static)$ ]] && still_vuln=true
done

if [[ -f /etc/xinetd.d/telnet ]]; then
  if grep -vE '^[[:space:]]*#' /etc/xinetd.d/telnet | grep -q "disable[[:space:]]*=[[:space:]]*no"; then
    still_vuln=true
  fi
fi

if [[ "$still_vuln" == false ]]; then
  method="disable"
  [[ ${#masked_services[@]} -gt 0 ]] && method="mask"
  printf "%s\n%s\n" "조치완료" "Telnet 서비스 중지 및 비활성화 완료 (${method})"
  exit 0
fi

# ========== Rollback ==========
# mask 해제
for svc in "${masked_services[@]}"; do
  [[ -n "$svc" ]] && systemctl unmask "$svc" 2>/dev/null
done

while IFS='|' read -r type info; do
  [[ -z "$type" ]] && continue
  case "$type" in
    SYSTEMD)
      svc="${info%%:*}"
      state="${info#*:}"
      [[ "$state" == "active" ]] && systemctl start "$svc" 2>/dev/null
      systemctl enable "$svc" 2>/dev/null
      ;;
    XINETD)
      [[ -f "${BACKUP_DIR}/xinetd_telnet.bak" ]] && cp -p "${BACKUP_DIR}/xinetd_telnet.bak" /etc/xinetd.d/telnet 2>/dev/null
      ;;
    MASKED) : ;; # 이미 위에서 처리
  esac
done < "$BACKUP_FILE"

# 롤백 완료 후 백업 파일 정리
rm -f "$BACKUP_FILE" "${BACKUP_DIR}/xinetd_telnet.bak" 2>/dev/null

printf "%s\n%s\n" "롤백완료" "검증 실패로 롤백 수행"
