#!/bin/bash

################################################################################
# 자동조치: U-43
# 항목명: NIS, NIS+ 점검
# 조치 내용: NIS 관련 서비스(ypserv, ypbind, ypxfrd, yppasswdd, ypupdated)
#           중지 및 자동시작 비활성화 (disable → mask 순차 시도)
#
# 사용법: U-43.sh <MODE> <BACKUP_DIR>
#   MODE: "apply" | "dry-run"
#   BACKUP_DIR: 백업 저장 경로 (apply 모드 시)
#
# 출력 (2줄):
#   Line 1: ACTION_STATUS (조치완료|조치불필요|조치실패|롤백완료|DRY-RUN)
#   Line 2: ACTION_DETAIL (상세 설명)
################################################################################

MODE="${1:-dry-run}"
BACKUP_DIR="${2:-}"

# NIS 서비스 목록 (systemd 서비스명)
NIS_SERVICES=(ypserv ypbind ypxfrd yppasswdd rpc-yppasswdd rpc-ypupdated)

# ========== STEP 1: Pre-check ==========
nis_running=()
nis_enabled=()
nis_procs=()

# systemd 서비스 확인
if command -v systemctl >/dev/null 2>&1; then
  for svc in "${NIS_SERVICES[@]}"; do
    if systemctl is-active --quiet "${svc}.service" 2>/dev/null; then
      nis_running+=("${svc}.service")
    fi
    if systemctl is-enabled --quiet "${svc}.service" 2>/dev/null; then
      nis_enabled+=("${svc}.service")
    fi
  done
fi

# 프로세스 확인
if command -v ps >/dev/null 2>&1; then
  ps_output=$(ps -eo comm,args 2>/dev/null)
  for proc in ypserv ypbind ypxfrd rpc.yppasswdd rpc.ypupdated; do
    if echo "$ps_output" | grep -v grep | grep -qE "(^|/)${proc}(\$|[[:space:]])"; then
      already=false
      for detected in "${nis_running[@]}"; do
        if [[ "$detected" == *"${proc%%.*}"* ]]; then
          already=true
          break
        fi
      done
      [[ "$already" == false ]] && nis_procs+=("$proc")
    fi
  done
fi

if [[ ${#nis_running[@]} -eq 0 && ${#nis_enabled[@]} -eq 0 && ${#nis_procs[@]} -eq 0 ]]; then
  printf "%s\n%s\n" "조치불필요" "NIS 서비스 비활성화 상태 (서비스/프로세스 미검출)"
  exit 0
fi

# ========== STEP 2: Dry-run ==========
if [[ "$MODE" == "dry-run" ]]; then
  changes=""
  for svc in "${nis_running[@]}"; do
    changes="${changes:+$changes; }systemctl stop ${svc}"
  done
  for svc in "${nis_enabled[@]}"; do
    changes="${changes:+$changes; }systemctl disable/mask ${svc}"
  done
  for proc in "${nis_procs[@]}"; do
    changes="${changes:+$changes; }kill ${proc} 프로세스"
  done
  printf "%s\n%s\n" "DRY-RUN" "변경 예정: ${changes}"
  exit 0
fi

# ========== STEP 3: Backup ==========
if [[ -z "$BACKUP_DIR" ]]; then
  printf "%s\n%s\n" "조치실패" "백업 디렉토리가 지정되지 않음"
  exit 0
fi

BACKUP_FILE="${BACKUP_DIR}/nis_service.meta"
{
  echo "RUNNING_SERVICES=$(IFS=','; echo "${nis_running[*]}")"
  echo "ENABLED_SERVICES=$(IFS=','; echo "${nis_enabled[*]}")"
  echo "PROCS=$(IFS=','; echo "${nis_procs[*]}")"
} > "$BACKUP_FILE"

# /etc/defaultdomain 백업 (존재 시)
if [[ -f /etc/defaultdomain ]]; then
  cp -p /etc/defaultdomain "${BACKUP_DIR}/defaultdomain.bak" 2>/dev/null
fi

# ========== STEP 4: Apply fix ==========
masked_services=()

# systemd 서비스 중지
for svc in "${nis_running[@]}"; do
  systemctl stop "$svc" 2>/dev/null
done

# systemd 서비스 비활성화 (disable → mask)
for svc in "${nis_enabled[@]}"; do
  systemctl disable "$svc" 2>/dev/null
  if systemctl is-enabled --quiet "$svc" 2>/dev/null; then
    systemctl mask "$svc" 2>/dev/null
    masked_services+=("$svc")
  fi
done

echo "MASKED_SERVICES=$(IFS=','; echo "${masked_services[*]}")" >> "$BACKUP_FILE"

# 잔여 프로세스 종료
for proc in "${nis_procs[@]}"; do
  pkill -f "$proc" 2>/dev/null
done

# ========== STEP 5: Verify ==========
still_running=false
still_enabled=false

if command -v systemctl >/dev/null 2>&1; then
  for svc in "${NIS_SERVICES[@]}"; do
    systemctl is-active --quiet "${svc}.service" 2>/dev/null && still_running=true
    systemctl is-enabled --quiet "${svc}.service" 2>/dev/null && still_enabled=true
  done
fi

still_procs=false
if command -v ps >/dev/null 2>&1; then
  for proc in ypserv ypbind ypxfrd rpc.yppasswdd rpc.ypupdated; do
    if ps -eo comm,args 2>/dev/null | grep -v grep | grep -qE "(^|/)${proc}(\$|[[:space:]])"; then
      still_procs=true
      break
    fi
  done
fi

if [[ "$still_running" == false && "$still_enabled" == false && "$still_procs" == false ]]; then
  method="disable"
  [[ ${#masked_services[@]} -gt 0 ]] && method="mask"
  detail="NIS 서비스 중지 및 비활성화 완료 (${method})"
  [[ ${#nis_running[@]} -gt 0 ]] && detail="${detail} (중지: $(IFS=','; echo "${nis_running[*]}"))"
  printf "%s\n%s\n" "조치완료" "$detail"
  exit 0
fi

# ========== Rollback ==========
# mask 해제
for svc in "${masked_services[@]}"; do
  [[ -n "$svc" ]] && systemctl unmask "$svc" 2>/dev/null
done

IFS=',' read -ra prev_enabled <<< "$(grep '^ENABLED_SERVICES=' "$BACKUP_FILE" | cut -d= -f2-)"
for svc in "${prev_enabled[@]}"; do
  [[ -n "$svc" ]] && systemctl enable "$svc" 2>/dev/null
done

IFS=',' read -ra prev_running <<< "$(grep '^RUNNING_SERVICES=' "$BACKUP_FILE" | cut -d= -f2-)"
for svc in "${prev_running[@]}"; do
  [[ -n "$svc" ]] && systemctl start "$svc" 2>/dev/null
done

# /etc/defaultdomain 복원
if [[ -f "${BACKUP_DIR}/defaultdomain.bak" ]]; then
  cp -p "${BACKUP_DIR}/defaultdomain.bak" /etc/defaultdomain 2>/dev/null
fi

# 롤백 완료 후 백업 파일 정리
rm -f "$BACKUP_FILE" "${BACKUP_DIR}/defaultdomain.bak" 2>/dev/null

printf "%s\n%s\n" "롤백완료" "검증 실패로 롤백 수행 (running=${still_running}, enabled=${still_enabled}, procs=${still_procs})"
