#!/bin/bash

################################################################################
# KISA 취약점 분석: U-56 (Ubuntu 24 전용)
# 항목명: FTP 서비스 접근 제어 설정
# 점검 내용: FTP 서비스에 비인가자의 접근 가능 여부 점검
# 판단 기준: 
#   양호: 특정 IP주소 또는 호스트에서만 FTP 서버에 접속할 수 있도록 접근 제어 설정을 적용한 경우
#   취약: FTP 서버에 접근 제어 설정을 적용하지 않은 경우
# 위험도: 하
################################################################################

status="양호"
current_state="FTP 서비스 미사용 (N/A)"

# 내부 변수
target_service=""
conf_file=""
access_control_found=false

# -----------------------------
# 1) systemd 상태 확인
# -----------------------------
is_running() {
  local svc_name="$1"
  command -v systemctl >/dev/null 2>&1 || return 1
  systemctl is-active --quiet "${svc_name}.service" 2>/dev/null
}
is_enabled() {
  local svc_name="$1"
  command -v systemctl >/dev/null 2>&1 || return 1
  systemctl is-enabled --quiet "${svc_name}.service" 2>/dev/null
}

# -----------------------------
# 2) 설정 파일 경로 결정 (Ubuntu 흔한 경로 포함)
# -----------------------------
get_vsftpd_conf() {
  if [[ -f "/etc/vsftpd.conf" ]]; then
    echo "/etc/vsftpd.conf"
  elif [[ -f "/etc/vsftpd/vsftpd.conf" ]]; then
    echo "/etc/vsftpd/vsftpd.conf"
  else
    echo ""
  fi
}

get_proftpd_conf() {
  if [[ -f "/etc/proftpd/proftpd.conf" ]]; then
    echo "/etc/proftpd/proftpd.conf"
  elif [[ -f "/etc/proftpd.conf" ]]; then
    echo "/etc/proftpd.conf"
  else
    echo ""
  fi
}

# -----------------------------
# 3) 검사 대상 선정 (Active > Enabled)  [설치 여부에 묶지 않음]
# -----------------------------
if is_running "vsftpd"; then
  target_service="vsftpd"
  conf_file="$(get_vsftpd_conf)"
elif is_running "proftpd"; then
  target_service="proftpd"
  conf_file="$(get_proftpd_conf)"
elif is_enabled "vsftpd"; then
  target_service="vsftpd"
  conf_file="$(get_vsftpd_conf)"
elif is_enabled "proftpd"; then
  target_service="proftpd"
  conf_file="$(get_proftpd_conf)"
fi

# -----------------------------
# 4) 1차 판정 (서비스 미사용 시 양호)
# -----------------------------
if [[ -z "$target_service" ]]; then
  status="양호"
  current_state="FTP 서비스(vsftpd/proftpd) 미구동(active/enabled 아님)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# -----------------------------
# 5) 설정 파일 존재/권한 체크
# -----------------------------
if [[ -z "$conf_file" || ! -f "$conf_file" ]]; then
  status="취약"
  current_state="${target_service} 활성 상태이나 설정 파일 미발견(경로 확인 필요)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

if [[ ! -r "$conf_file" ]]; then
  status="점검 불가"
  current_state="설정 파일($conf_file) 읽기 권한 없음 - root(sudo)로 실행 필요"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

conf_content="$(grep -vE '^[[:space:]]*#' "$conf_file" | sed '/^[[:space:]]*$/d')"

# -----------------------------
# 6) 공용 보조 함수 (원본 유지)
# -----------------------------
strip_comments() {
  grep -vE '^[[:space:]]*#' "$1" 2>/dev/null | sed '/^[[:space:]]*$/d'
}

has_specific_target_token() {
  local line="$1"
  local clients
  clients="$(printf "%s" "$line" | awk -F: '{print $2}')"
  clients="$(echo "$clients" | tr -d '[:space:]')"
  [[ -z "$clients" ]] && return 1

  if echo "$clients" | grep -qiE '^(ALL|all)$'; then return 1; fi
  if echo "$clients" | grep -qiE '^(ALL|all)(,|$)'; then return 1; fi

  if echo "$clients" | grep -qE '([0-9]{1,3}\.){3}[0-9]{1,3}(/([0-9]|[1-2][0-9]|3[0-2]))?'; then
    return 0
  fi
  if echo "$clients" | grep -qE '[A-Za-z0-9._-]+'; then
    return 0
  fi
  return 1
}

# -----------------------------
# 7) vsftpd 접근제어 점검 (tcp_wrappers + hosts.allow allowlist)
#  - Ubuntu24는 tcpwrappers/hosts.allow/deny가 아예 없을 수 있어,
#    그 경우는 "접근제어 확인 불가/미흡" 쪽으로 보수 처리(취약)
# -----------------------------
check_vsftpd_access_control() {
  local wrappers_on=false
  local allow_ok=false
  local deny_ok=false

  if echo "$conf_content" | grep -iqE '^[[:space:]]*tcp_wrappers[[:space:]]*=[[:space:]]*YES([[:space:]]*$|[[:space:]]+)'; then
    wrappers_on=true
  fi
  [[ "$wrappers_on" != true ]] && return 1

  if [[ -f /etc/hosts.allow ]]; then
    local allow_content
    allow_content="$(strip_comments /etc/hosts.allow)"
    while IFS= read -r line; do
      if echo "$line" | grep -iqE '^(vsftpd|ALL)[[:space:]]*:'; then
        if has_specific_target_token "$line"; then
          allow_ok=true
          break
        fi
      fi
    done <<< "$allow_content"
  fi

  if [[ -f /etc/hosts.deny ]]; then
    local deny_content
    deny_content="$(strip_comments /etc/hosts.deny)"
    if echo "$deny_content" | grep -iqE '^(ALL|vsftpd)[[:space:]]*:[[:space:]]*ALL([[:space:]]*$|[[:space:]]+)'; then
      deny_ok=true
    fi
  fi

  [[ "$allow_ok" == true ]]
}

# -----------------------------
# 8) proftpd 접근제어 점검 (<Limit LOGIN>)
# -----------------------------
check_proftpd_access_control() {
  local in_limit=0
  local saw_allow_specific=false
  local saw_allow_all=false

  while IFS= read -r line; do
    l="$(echo "$line" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    [[ -z "$l" ]] && continue

    if echo "$l" | grep -iqE '^<Limit[[:space:]]+LOGIN>'; then
      in_limit=1
      continue
    fi
    if [[ $in_limit -eq 1 ]] && echo "$l" | grep -iqE '^</Limit>'; then
      break
    fi

    if [[ $in_limit -eq 1 ]]; then
      if echo "$l" | grep -iqE '^Allow[[:space:]]+from[[:space:]]+all([[:space:]]*$)'; then
        saw_allow_all=true
      fi

      if echo "$l" | grep -iqE '^Allow[[:space:]]+from[[:space:]]+'; then
        token="$(echo "$l" | sed -n 's/^Allow[[:space:]]\+from[[:space:]]\+//Ip' | awk '{print $1}')"
        if [[ -n "$token" ]] && ! echo "$token" | grep -qiE '^(all|ALL)$'; then
          if echo "$token" | grep -qE '([0-9]{1,3}\.){3}[0-9]{1,3}(/([0-9]|[1-2][0-9]|3[0-2]))?' || \
             echo "$token" | grep -qE '^[A-Za-z0-9._-]+$'; then
            saw_allow_specific=true
          fi
        fi
      fi
    fi
  done <<< "$conf_content"

  [[ "$saw_allow_all" == true ]] && return 1
  [[ "$saw_allow_specific" == true ]]
}

# -----------------------------
# 9) 실제 점검 수행
# -----------------------------
extra_note=""

if [[ "$target_service" == "vsftpd" ]]; then
  if check_vsftpd_access_control; then
    access_control_found=true
    if [[ -f /etc/hosts.deny ]] && strip_comments /etc/hosts.deny | grep -iqE '^(ALL|vsftpd)[[:space:]]*:[[:space:]]*ALL'; then
      extra_note="(hosts.allow allowlist + hosts.deny 기본 차단)"
    else
      extra_note="(hosts.allow allowlist 확인됨 / hosts.deny 기본 차단은 미확인)"
    fi
  fi
elif [[ "$target_service" == "proftpd" ]]; then
  if check_proftpd_access_control; then
    access_control_found=true
    extra_note="(<Limit LOGIN>에서 특정 대상 Allow 확인)"
  fi
fi

# -----------------------------
# 10) 결과 판정
# -----------------------------
if [[ "$access_control_found" == true ]]; then
  status="양호"
  current_state="${target_service} 활성 상태, IP/Host 기반 접근 제어 설정 확인됨 ${extra_note}"
else
  status="취약"
  if [[ "$target_service" == "vsftpd" ]]; then
    current_state="${target_service} 활성 상태, 접근 제어 미흡: tcp_wrappers/hosts.allow allowlist(특정 IP/Host) 미확인"
  else
    current_state="${target_service} 활성 상태, 접근 제어 미흡: <Limit LOGIN>에서 특정 IP/Host Allow 규칙 미확인"
  fi
fi

printf "%s\n%s\n" "$status" "$current_state"
exit 0
