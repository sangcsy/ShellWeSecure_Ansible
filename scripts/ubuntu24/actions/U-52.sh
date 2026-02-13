#!/bin/bash

################################################################################
# 자동조치: U-52
# 항목명: Telnet 서비스 비활성화
# 조치 내용:
#   - systemd: telnet.socket / telnet.service 중지 및 disable→mask
#   - xinetd: /etc/xinetd.d/telnet disable=yes
#   - inetd: /etc/inetd.conf 및 /etc/inetd.conf.d/* 에서 telnet 라인 주석 처리
#
# 사용법: U-52.sh <MODE> <BACKUP_DIR>
#   MODE: "apply" | "dry-run"
#   BACKUP_DIR: 백업 저장 경로 (apply 모드 시)  # 백업은 네가 무시해도 된다 했지만 형식 유지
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

  command -v systemctl >/dev/null 2>&1 || return 0

  active_state=$(systemctl is-active "$svc" 2>/dev/null || echo "inactive")
  enabled_state=$(systemctl is-enabled "$svc" 2>/dev/null || echo "disabled")

  if [[ "$active_state" == "active" ]]; then
    is_running=true
    reasons+=("Systemd:${svc} 실행 중")
    services_to_stop+=("${svc}:active")
  elif [[ "$enabled_state" =~ ^(enabled|static)$ ]] && [[ "$enabled_state" != "masked" ]]; then
    is_running=true
    reasons+=("Systemd:${svc} 자동 실행 설정(${enabled_state})")
    services_to_stop+=("${svc}:enabled")
  fi
}

check_systemd_service "telnet.socket"
check_systemd_service "telnet.service"

# xinetd 점검
xinetd_vuln=false
if [[ -f /etc/xinetd.d/telnet ]]; then
  if grep -vE '^[[:space:]]*#' /etc/xinetd.d/telnet | grep -qE "disable[[:space:]]*=[[:space:]]*no"; then
    is_running=true
    xinetd_vuln=true
    reasons+=("xinetd: /etc/xinetd.d/telnet disable=no")
  fi
fi

# inetd 점검
inetd_vuln=false
inetd_files=()

# /etc/inetd.conf
if [[ -f /etc/inetd.conf ]]; then
  if grep -vE '^[[:space:]]*#' /etc/inetd.conf | grep -qw "telnet"; then
    is_running=true
    inetd_vuln=true
    inetd_files+=("/etc/inetd.conf")
    reasons+=("inetd: /etc/inetd.conf telnet 활성")
  fi
fi

# /etc/inetd.conf.d/*
if [[ -d /etc/inetd.conf.d ]]; then
  if grep -RhvE '^[[:space:]]*#' /etc/inetd.conf.d 2>/dev/null | grep -qw "telnet"; then
    is_running=true
    inetd_vuln=true
    # 실제로 telnet이 들어있는 파일만 추려서 기록
    while IFS= read -r f; do
      [[ -n "$f" ]] && inetd_files+=("$f")
    done < <(grep -RIlw "telnet" /etc/inetd.conf.d 2>/dev/null || true)
    reasons+=("inetd: /etc/inetd.conf.d/* telnet 활성")
  fi
fi

if [[ "$is_running" == false ]]; then
  printf "%s\n%s\n" "조치불필요" "Telnet 서비스 비활성화 상태"
  exit 0
fi

# ========== STEP 2: Dry-run ==========
if [[ "$MODE" == "dry-run" ]]; then
  planned=""
  [[ ${#services_to_stop[@]} -gt 0 ]] && planned="${planned}systemd stop/disable/mask; "
  [[ "$xinetd_vuln" == true ]] && planned="${planned}xinetd disable=yes; "
  [[ "$inetd_vuln" == true ]] && planned="${planned}inetd telnet 라인 주석처리 + inetd 재시작; "
  printf "%s\n%s\n" "DRY-RUN" "변경 예정: ${planned% } (사유: $(IFS='; '; echo "${reasons[*]}"))"
  exit 0
fi

# ========== STEP 3: Backup (옵션, 형식만 유지) ==========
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

# inetd 백업 (파일별)
if [[ "$inetd_vuln" == true ]]; then
  for f in "${inetd_files[@]}"; do
    [[ -f "$f" ]] || continue
    bname="$(echo "$f" | tr '/' '_')"
    cp -p "$f" "${BACKUP_DIR}/${bname}.bak" 2>/dev/null
    echo "INETD|${f}|${BACKUP_DIR}/${bname}.bak" >> "$BACKUP_FILE"
  done
fi

# ========== STEP 4: Apply fix ==========
masked_services=()

# 4-1) systemd 중지/disable/mask
if command -v systemctl >/dev/null 2>&1; then
  for svc_info in "${services_to_stop[@]}"; do
    svc="${svc_info%%:*}"
    state="${svc_info#*:}"

    [[ "$state" == "active" ]] && systemctl stop "$svc" 2>/dev/null
    systemctl disable "$svc" 2>/dev/null

    if systemctl is-enabled --quiet "$svc" 2>/dev/null; then
      systemctl mask "$svc" 2>/dev/null
      masked_services+=("$svc")
    fi
  done
fi

# 4-2) xinetd disable=yes
if [[ "$xinetd_vuln" == true ]]; then
  sed -i -E 's/^[[:space:]]*disable[[:space:]]*=[[:space:]]*no/disable = yes/I' /etc/xinetd.d/telnet 2>/dev/null
  # xinetd 재시작/리로드 시도
  if command -v systemctl >/dev/null 2>&1; then
    systemctl reload xinetd 2>/dev/null || systemctl restart xinetd 2>/dev/null || true
  fi
fi

# 4-3) inetd telnet 라인 주석 처리
inetd_changed=false
comment_telnet_lines() {
  local file="$1"
  [[ -f "$file" ]] || return 0

  # 이미 주석(#)인 라인은 건드리지 않고,
  # telnet 단어가 포함된 "활성 라인"만 맨 앞에 # 추가
  if grep -vE '^[[:space:]]*#' "$file" 2>/dev/null | grep -qw "telnet"; then
    sed -i -E '/^[[:space:]]*#/! { /(^|[[:space:]])telnet([[:space:]]|$)/ s/^[[:space:]]*/# / }' "$file" 2>/dev/null
    inetd_changed=true
  fi
}

# /etc/inetd.conf
comment_telnet_lines "/etc/inetd.conf"

# /etc/inetd.conf.d/*
if [[ -d /etc/inetd.conf.d ]]; then
  # telnet 포함된 파일만 대상으로
  while IFS= read -r f; do
    [[ -n "$f" ]] && comment_telnet_lines "$f"
  done < <(grep -RIlw "telnet" /etc/inetd.conf.d 2>/dev/null || true)
fi

# inetd 재시작(존재하는 서비스만)
if [[ "$inetd_changed" == true ]] && command -v systemctl >/dev/null 2>&1; then
  systemctl restart inetutils-inetd 2>/dev/null || true
  systemctl restart openbsd-inetd 2>/dev/null || true
  systemctl restart inetd 2>/dev/null || true
fi

# ========== STEP 5: Verify ==========
still_vuln=false

# systemd 검증
if command -v systemctl >/dev/null 2>&1; then
  for svc in telnet.socket telnet.service; do
    active_state=$(systemctl is-active "$svc" 2>/dev/null || echo "inactive")
    enabled_state=$(systemctl is-enabled "$svc" 2>/dev/null || echo "disabled")
    [[ "$active_state" == "active" ]] && still_vuln=true
    [[ "$enabled_state" =~ ^(enabled|static)$ ]] && [[ "$enabled_state" != "masked" ]] && still_vuln=true
  done
fi

# xinetd 검증
if [[ -f /etc/xinetd.d/telnet ]]; then
  if grep -vE '^[[:space:]]*#' /etc/xinetd.d/telnet | grep -qE "disable[[:space:]]*=[[:space:]]*no"; then
    still_vuln=true
  fi
fi

# inetd 검증
if [[ -f /etc/inetd.conf ]]; then
  if grep -vE '^[[:space:]]*#' /etc/inetd.conf | grep -qw "telnet"; then
    still_vuln=true
  fi
fi
if [[ -d /etc/inetd.conf.d ]]; then
  if grep -RhvE '^[[:space:]]*#' /etc/inetd.conf.d 2>/dev/null | grep -qw "telnet"; then
    still_vuln=true
  fi
fi

if [[ "$still_vuln" == false ]]; then
  method="disable"
  [[ ${#masked_services[@]} -gt 0 ]] && method="mask"
  extra=""
  [[ "$inetd_changed" == true ]] && extra="${extra:+$extra; }inetd 주석처리"
  [[ "$xinetd_vuln" == true ]] && extra="${extra:+$extra; }xinetd disable=yes"
  printf "%s\n%s\n" "조치완료" "Telnet 비활성화 완료 (${method})${extra:+ - ${extra}}"
  exit 0
fi

printf "%s\n%s\n" "조치실패" "조치 후에도 telnet 활성 흔적 존재(점검 스크립트 기준). /etc/inetd.conf, /etc/inetd.conf.d, xinetd, systemd 상태 재확인 필요"
