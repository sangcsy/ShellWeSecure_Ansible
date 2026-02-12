#!/bin/bash

################################################################################
# 자동조치: U-41
# 항목명: 불필요한 automountd 제거
# 조치 내용: autofs 서비스 중지 및 자동시작 비활성화 (disable → mask 순차 시도)
#
# 사용법: U-41.sh <MODE> <BACKUP_DIR>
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
service_running=false
service_enabled=false
found_service=""

if command -v systemctl >/dev/null 2>&1; then
  for svc in autofs automount; do
    if systemctl is-active --quiet "${svc}.service" 2>/dev/null; then
      service_running=true
      found_service="${svc}.service"
    fi
    if systemctl is-enabled --quiet "${svc}.service" 2>/dev/null; then
      service_enabled=true
      [[ -z "$found_service" ]] && found_service="${svc}.service"
    fi
  done
fi

# 프로세스 확인 (systemctl 없는 경우)
if [[ "$service_running" == false ]] && ! command -v systemctl >/dev/null 2>&1; then
  auto_procs=$(ps -eo comm,args 2>/dev/null | grep -v grep | grep -E 'automount|autofs' | wc -l)
  if (( auto_procs > 0 )); then
    service_running=true
    found_service="automount process"
  fi
fi

if [[ "$service_running" == false && "$service_enabled" == false ]]; then
  printf "%s\n%s\n" "조치불필요" "automountd(autofs) 서비스 비활성화 상태"
  exit 0
fi

# ========== STEP 2: Dry-run ==========
if [[ "$MODE" == "dry-run" ]]; then
  changes=""
  [[ "$service_running" == true ]] && changes="systemctl stop ${found_service}"
  [[ "$service_enabled" == true ]] && changes="${changes:+$changes; }systemctl disable/mask ${found_service}"
  printf "%s\n%s\n" "DRY-RUN" "변경 예정: ${changes}"
  exit 0
fi

# ========== STEP 3: Backup (서비스 상태 기록) ==========
if [[ -z "$BACKUP_DIR" ]]; then
  printf "%s\n%s\n" "조치실패" "백업 디렉토리가 지정되지 않음"
  exit 0
fi

BACKUP_FILE="${BACKUP_DIR}/autofs_service.meta"
echo "SERVICE=${found_service}" > "$BACKUP_FILE"
echo "WAS_RUNNING=${service_running}" >> "$BACKUP_FILE"
echo "WAS_ENABLED=${service_enabled}" >> "$BACKUP_FILE"

# ========== STEP 4: Apply fix ==========
svc_name="${found_service%.service}"
was_masked=false

if [[ "$service_running" == true ]]; then
  systemctl stop "${svc_name}.service" 2>/dev/null
fi

if [[ "$service_enabled" == true ]]; then
  systemctl disable "${svc_name}.service" 2>/dev/null
  # disable 후에도 enabled면 mask 시도 (systemd preset 대응)
  if systemctl is-enabled --quiet "${svc_name}.service" 2>/dev/null; then
    systemctl mask "${svc_name}.service" 2>/dev/null
    was_masked=true
  fi
fi

echo "WAS_MASKED=${was_masked}" >> "$BACKUP_FILE"

# ========== STEP 5: Verify ==========
still_running=false
still_enabled=false

for svc in autofs automount; do
  systemctl is-active --quiet "${svc}.service" 2>/dev/null && still_running=true
  systemctl is-enabled --quiet "${svc}.service" 2>/dev/null && still_enabled=true
done

if [[ "$still_running" == false && "$still_enabled" == false ]]; then
  method="disable"
  [[ "$was_masked" == true ]] && method="mask"
  printf "%s\n%s\n" "조치완료" "${found_service} 중지 및 비활성화 완료 (${method})"
  exit 0
fi

# ========== Rollback ==========
source "$BACKUP_FILE" 2>/dev/null
svc_name="${SERVICE%.service}"

# mask 해제 (mask 했을 경우)
if [[ "$WAS_MASKED" == "true" ]]; then
  systemctl unmask "${svc_name}.service" 2>/dev/null
fi

if [[ "$WAS_ENABLED" == "true" ]]; then
  systemctl enable "${svc_name}.service" 2>/dev/null
fi
if [[ "$WAS_RUNNING" == "true" ]]; then
  systemctl start "${svc_name}.service" 2>/dev/null
fi

# 롤백 완료 후 백업 파일 정리 (원래 상태로 복원됨)
rm -f "$BACKUP_FILE" 2>/dev/null

printf "%s\n%s\n" "롤백완료" "검증 실패로 롤백 수행 (running=${still_running}, enabled=${still_enabled})"
