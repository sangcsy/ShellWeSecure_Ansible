#!/bin/bash

################################################################################
# 자동조치: U-62
# 항목명: 로그인 경고 메시지 설정
# 조치 내용: /etc/motd, /etc/issue, /etc/issue.net 생성 + SSH Banner 설정
#
# 사용법: U-62.sh <MODE> <BACKUP_DIR>
#   MODE: "apply" | "dry-run"
#   BACKUP_DIR: 백업 저장 경로 (apply 모드 시)
#
# 출력 (2줄):
#   Line 1: ACTION_STATUS (조치완료|조치불필요|조치실패|롤백완료|DRY-RUN)
#   Line 2: ACTION_DETAIL (상세 설명)
################################################################################

MODE="${1:-dry-run}"
BACKUP_DIR="${2:-}"

BANNER_MSG="WARNING: Authorized users only. All activity may be monitored and reported."
SSHD_CONFIG="/etc/ssh/sshd_config"

# ========== STEP 1: Pre-check ==========
vuln_items=()

# /etc/motd 확인
if [[ ! -f /etc/motd ]] || [[ ! -s /etc/motd ]]; then
  vuln_items+=("/etc/motd")
fi

# /etc/issue 확인
if [[ ! -f /etc/issue ]] || [[ ! -s /etc/issue ]]; then
  vuln_items+=("/etc/issue")
fi

# /etc/issue.net 확인
if [[ ! -f /etc/issue.net ]] || [[ ! -s /etc/issue.net ]]; then
  vuln_items+=("/etc/issue.net")
fi

# SSH Banner 확인 (Ubuntu: ssh 또는 sshd 서비스명)
ssh_active=false
for svc in ssh sshd; do
  if systemctl is-active --quiet "$svc" 2>/dev/null; then
    ssh_active=true
    break
  fi
done

if [[ "$ssh_active" == true ]]; then
  if [[ -f "$SSHD_CONFIG" ]]; then
    banner_line="$(grep -E '^Banner' "$SSHD_CONFIG" 2>/dev/null)"
    if [[ -z "$banner_line" ]]; then
      vuln_items+=("SSH:Banner미설정")
    else
      banner_file="$(echo "$banner_line" | awk '{print $2}')"
      if [[ ! -f "$banner_file" ]] || [[ ! -s "$banner_file" ]]; then
        vuln_items+=("SSH:Banner파일(${banner_file})없음/비어있음")
      fi
    fi
  fi
fi

if [[ ${#vuln_items[@]} -eq 0 ]]; then
  printf "%s\n%s\n" "조치불필요" "모든 로그인 경고 메시지 설정 양호"
  exit 0
fi

# ========== STEP 2: Dry-run ==========
if [[ "$MODE" == "dry-run" ]]; then
  detail="$(IFS=', '; echo "${vuln_items[*]}")"
  printf "%s\n%s\n" "DRY-RUN" "변경 예정: 경고 메시지 설정/수정 대상 - ${detail}"
  exit 0
fi

# ========== STEP 3: Backup ==========
if [[ -z "$BACKUP_DIR" ]]; then
  printf "%s\n%s\n" "조치실패" "백업 디렉토리가 지정되지 않음"
  exit 0
fi

BACKUP_FILE="${BACKUP_DIR}/banner_backup.meta"
> "$BACKUP_FILE"

for item in "${vuln_items[@]}"; do
  case "$item" in
    /etc/motd|/etc/issue|/etc/issue.net)
      if [[ -f "$item" ]]; then
        cp -p "$item" "${BACKUP_DIR}/$(echo "$item" | tr '/' '_').bak" 2>/dev/null
        echo "FILE_EXISTS|${item}" >> "$BACKUP_FILE"
      else
        echo "FILE_NOT_EXISTS|${item}" >> "$BACKUP_FILE"
      fi
      ;;
    SSH:*)
      if [[ -f "$SSHD_CONFIG" ]]; then
        cp -p "$SSHD_CONFIG" "${BACKUP_DIR}/sshd_config_banner.bak" 2>/dev/null
        echo "SSH_CONFIG|${SSHD_CONFIG}" >> "$BACKUP_FILE"
      fi
      ;;
  esac
done

# ========== STEP 4: Apply fix ==========
applied=()

for item in "${vuln_items[@]}"; do
  case "$item" in
    /etc/motd)
      echo "$BANNER_MSG" > /etc/motd
      applied+=("/etc/motd")
      ;;
    /etc/issue)
      echo "$BANNER_MSG" > /etc/issue
      applied+=("/etc/issue")
      ;;
    /etc/issue.net)
      echo "$BANNER_MSG" > /etc/issue.net
      applied+=("/etc/issue.net")
      ;;
    SSH:*)
      # SSH Banner 설정
      if [[ -f "$SSHD_CONFIG" ]]; then
        # /etc/issue.net을 배너 파일로 사용
        if grep -qE '^[[:space:]]*#?[[:space:]]*Banner' "$SSHD_CONFIG"; then
          sed -i 's|^[[:space:]]*#\?[[:space:]]*Banner.*|Banner /etc/issue.net|' "$SSHD_CONFIG"
        else
          echo "Banner /etc/issue.net" >> "$SSHD_CONFIG"
        fi
        # issue.net이 비어있으면 내용 추가
        [[ ! -s /etc/issue.net ]] && echo "$BANNER_MSG" > /etc/issue.net
        applied+=("SSH:Banner=/etc/issue.net")
      fi
      ;;
  esac
done

# ========== STEP 5: Verify ==========
# SSH 설정 문법 검증
if printf '%s\n' "${applied[@]}" | grep -q "SSH:"; then
  if command -v sshd >/dev/null 2>&1; then
    if ! sshd -t 2>/dev/null; then
      # 문법 오류 시 SSH 설정만 롤백
      if [[ -f "${BACKUP_DIR}/sshd_config_banner.bak" ]]; then
        cp -p "${BACKUP_DIR}/sshd_config_banner.bak" "$SSHD_CONFIG" 2>/dev/null
      fi
    fi
  fi
fi

# 배너 파일 존재/내용 확인
verify_ok=true
for item in /etc/motd /etc/issue /etc/issue.net; do
  if printf '%s\n' "${vuln_items[@]}" | grep -qx "$item"; then
    if [[ ! -f "$item" ]] || [[ ! -s "$item" ]]; then
      verify_ok=false
    fi
  fi
done

if [[ "$verify_ok" == true ]]; then
  printf "%s\n%s\n" "조치완료" "로그인 경고 메시지 설정 완료: $(IFS=', '; echo "${applied[*]}")"
  exit 0
fi

# ========== Rollback ==========
while IFS='|' read -r type path; do
  [[ -z "$type" ]] && continue
  case "$type" in
    FILE_EXISTS)
      bak_name="$(echo "$path" | tr '/' '_').bak"
      [[ -f "${BACKUP_DIR}/${bak_name}" ]] && cp -p "${BACKUP_DIR}/${bak_name}" "$path" 2>/dev/null
      ;;
    FILE_NOT_EXISTS)
      rm -f "$path" 2>/dev/null
      ;;
    SSH_CONFIG)
      [[ -f "${BACKUP_DIR}/sshd_config_banner.bak" ]] && cp -p "${BACKUP_DIR}/sshd_config_banner.bak" "$path" 2>/dev/null
      ;;
  esac
done < "$BACKUP_FILE"

# 롤백 완료 후 백업 파일 정리
rm -f "$BACKUP_FILE" 2>/dev/null
rm -f "${BACKUP_DIR}/_etc_motd.bak" "${BACKUP_DIR}/_etc_issue.bak" "${BACKUP_DIR}/_etc_issue.net.bak" 2>/dev/null
rm -f "${BACKUP_DIR}/sshd_config_banner.bak" 2>/dev/null

printf "%s\n%s\n" "롤백완료" "검증 실패로 롤백 수행"
