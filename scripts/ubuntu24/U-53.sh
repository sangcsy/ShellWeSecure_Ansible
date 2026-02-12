#!/bin/bash

################################################################################
# KISA 취약점 분석: U-53 (Ubuntu 24 전용) 
# 항목명: FTP 서비스 정보 노출 제한
# 점검 내용: FTP 서비스(vsftpd/proftpd)의 설치/구동 여부 및 배너 설정 점검
# 판단 기준:
#   양호: FTP 서비스가 미설치이거나, 설치되어 있어도 배너 설정이 적용된 경우
#   취약: FTP 서비스가 실행 중이며, 배너 설정이 없어 기본 버전 정보가 노출되는 경우
################################################################################

status="양호"
current_state="FTP 서비스 미사용 (N/A)"

vsftpd_installed=false
proftpd_installed=false
declare -a active_services=()
detail_messages=()
has_vulnerability=false

# -----------------------------
# 1) 패키지 설치 여부 확인 (Ubuntu: dpkg)  [보조정보]
# -----------------------------
is_pkg_installed() {
  local p="$1"
  command -v dpkg-query >/dev/null 2>&1 || return 1
  dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q "install ok installed"
}

is_pkg_installed "vsftpd"  && vsftpd_installed=true
is_pkg_installed "proftpd" && proftpd_installed=true

# -----------------------------
# 2) Systemd 상태 확인 함수
# -----------------------------
is_active() {
  local svc="$1"
  command -v systemctl >/dev/null 2>&1 || return 1
  [[ "$(systemctl is-active "$svc" 2>/dev/null || echo "unknown")" == "active" ]]
}
is_enabled() {
  local svc="$1"
  command -v systemctl >/dev/null 2>&1 || return 1
  local state
  state="$(systemctl is-enabled "$svc" 2>/dev/null || echo "unknown")"
  [[ "$state" =~ ^(enabled|static)$ ]] && [[ "$state" != "masked" ]]
}

# -----------------------------
# 3) 실행 중/활성화 서비스 탐지 (설치여부와 무관하게 먼저 본다: Ubuntu 안정)
# -----------------------------
# 1순위 Active
if is_active "vsftpd"; then active_services+=("vsftpd"); fi
if is_active "proftpd"; then active_services+=("proftpd"); fi

# 2순위 Enabled (Active가 하나도 없을 때만)
if [[ "${#active_services[@]}" -eq 0 ]]; then
  if is_enabled "vsftpd"; then active_services+=("vsftpd"); fi
  if [[ "${#active_services[@]}" -eq 0 ]] && is_enabled "proftpd"; then
    active_services+=("proftpd")
  fi
fi

# -----------------------------
# 4) 포트 리스닝 확인(21/tcp)
# -----------------------------
ftp_port_listening=false
if command -v ss >/dev/null 2>&1; then
  if ss -tlnp 2>/dev/null | grep -qE ':21[[:space:]]'; then
    ftp_port_listening=true
  fi
elif command -v netstat >/dev/null 2>&1; then
  if netstat -tlnp 2>/dev/null | grep -qE ':21[[:space:]]'; then
    ftp_port_listening=true
  fi
fi

# -----------------------------
# 5) 1차 판정
# -----------------------------
if [[ "${#active_services[@]}" -eq 0 ]]; then
  if [[ "$ftp_port_listening" == true ]]; then
    status="취약"
    current_state="FTP 포트(21) 리스닝 중이나 vsftpd/proftpd 서비스 상태 미확인(수동 확인 필요)"
  elif [[ "$vsftpd_installed" == true || "$proftpd_installed" == true ]]; then
    status="양호"
    current_state="FTP 패키지는 설치되어 있으나, 서비스가 비활성화 상태임"
  else
    status="양호"
    current_state="FTP 서비스(vsftpd/proftpd) 미설치 및 미구동"
  fi
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# -----------------------------
# 6) 설정 파일 경로 결정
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
  # Ubuntu는 /etc/proftpd/proftpd.conf가 흔함
  if [[ -f "/etc/proftpd/proftpd.conf" ]]; then
    echo "/etc/proftpd/proftpd.conf"
  elif [[ -f "/etc/proftpd.conf" ]]; then
    echo "/etc/proftpd.conf"
  else
    echo ""
  fi
}

# -----------------------------
# 7) vsftpd 배너 설정 검증
# -----------------------------
check_vsftpd_banner() {
  local conf_file="$1"
  local conf_content banner_found=false

  conf_content="$(grep -vE '^[[:space:]]*#' "$conf_file" 2>/dev/null | sed 's/#.*$//')"

  if echo "$conf_content" | grep -qE '^[[:space:]]*ftpd_banner[[:space:]]*=[[:space:]]*[^[:space:]]'; then
    banner_found=true
  fi

  if echo "$conf_content" | grep -qE '^[[:space:]]*banner_file[[:space:]]*=[[:space:]]*[^[:space:]]'; then
    local banner_file_path
    banner_file_path="$(echo "$conf_content" | grep -E '^[[:space:]]*banner_file[[:space:]]*=' | head -n1 | cut -d'=' -f2 | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    if [[ -n "$banner_file_path" && -f "$banner_file_path" ]]; then
      banner_found=true
    elif [[ -n "$banner_file_path" && ! -f "$banner_file_path" ]]; then
      echo "warn:banner_file 설정됨($banner_file_path)이나 파일 부재"
      return 1
    fi
  fi

  [[ "$banner_found" == true ]]
}

# -----------------------------
# 8) proftpd 배너 설정 검증 (grep -P 제거)
# -----------------------------
check_proftpd_banner() {
  local conf_file="$1"
  local conf_content ident_line ident_msg

  conf_content="$(grep -vE '^[[:space:]]*#' "$conf_file" 2>/dev/null | sed 's/#.*$//')"

  if echo "$conf_content" | grep -iE '^[[:space:]]*ServerIdent[[:space:]]+off([[:space:]]|$)' >/dev/null; then
    return 0
  fi

  ident_line="$(echo "$conf_content" | grep -iE '^[[:space:]]*ServerIdent[[:space:]]+on[[:space:]]+' | head -n1)"
  if [[ -n "$ident_line" ]]; then
    # "..." 안의 문자열만 추출(PCRE 없이)
    ident_msg="$(echo "$ident_line" | sed -n 's/.*"\([^"]\+\)".*/\1/p')"
    if [[ -n "$ident_msg" ]]; then
      if echo "$ident_msg" | grep -iE '(proftpd|version|[0-9]+\.[0-9]+)' >/dev/null; then
        echo "warn:ServerIdent 커스텀 메시지에 버전 정보 의심됨"
        return 1
      fi
      return 0
    fi
  fi

  return 1
}

# -----------------------------
# 9) 점검 수행
# -----------------------------
for service in "${active_services[@]}"; do
  conf_file=""

  if [[ "$service" == "vsftpd" ]]; then
    conf_file="$(get_vsftpd_conf)"
  elif [[ "$service" == "proftpd" ]]; then
    conf_file="$(get_proftpd_conf)"
  fi

  if [[ -z "$conf_file" ]]; then
    has_vulnerability=true
    detail_messages+=("${service}: 설정 파일 미발견 (기본 배너 노출)")
    continue
  fi

  if [[ ! -r "$conf_file" ]]; then
    status="점검 불가"
    current_state="설정 파일($conf_file) 읽기 권한 없음 - root(sudo)로 실행 필요"
    printf "%s\n%s\n" "$status" "$current_state"
    exit 0
  fi

  if [[ "$service" == "vsftpd" ]]; then
    out="$(check_vsftpd_banner "$conf_file" 2>&1)"
    if [[ $? -eq 0 ]]; then
      detail_messages+=("${service}: 배너 설정 적용됨 ✓")
    else
      has_vulnerability=true
      [[ -n "$out" ]] && detail_messages+=("${service}: ${out}") || detail_messages+=("${service}: 배너 설정 미흡 (기본 버전 정보 노출 위험)")
    fi
  elif [[ "$service" == "proftpd" ]]; then
    out="$(check_proftpd_banner "$conf_file" 2>&1)"
    if [[ $? -eq 0 ]]; then
      detail_messages+=("${service}: 배너 설정 적용됨 ✓")
    else
      has_vulnerability=true
      [[ -n "$out" ]] && detail_messages+=("${service}: ${out}") || detail_messages+=("${service}: ServerIdent 설정 미흡 (기본 버전 정보 노출 위험)")
    fi
  fi
done

# -----------------------------
# 10) 최종 판정
# -----------------------------
if [[ "$has_vulnerability" == true ]]; then
  status="취약"
  current_state="FTP 서비스 구동 중, 정보 노출 방지 설정 미흡: "
  for msg in "${detail_messages[@]}"; do
    current_state+="${msg} | "
  done
  current_state="${current_state% | }"
else
  status="양호"
  current_state="FTP 서비스 구동 중, 모든 서비스의 정보 노출 방지 설정(배너) 적용됨"
  if [[ "${#detail_messages[@]}" -gt 0 ]]; then
    current_state+=" ("
    for msg in "${detail_messages[@]}"; do
      current_state+="${msg}, "
    done
    current_state="${current_state%, })"
  fi
fi

printf "%s\n%s\n" "$status" "$current_state"
exit 0
