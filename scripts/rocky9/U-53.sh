#!/bin/bash

################################################################################
# KISA 취약점 분석: U-53 (Rocky 9) - Improved Version
# 항목명: FTP 서비스 정보 노출 제한
# 점검 내용: FTP 서비스(vsftpd 등)의 설치 여부 및 배너 설정 점검
# 판단 기준:
#   양호: FTP 서비스가 미설치이거나, 설치되어 있어도 배너 설정이 적용된 경우
#   취약: FTP 서비스가 실행 중이며, 배너 설정이 없어 기본 버전 정보가 노출되는 경우
# 난이도: 하
################################################################################

status="양호"
current_state="FTP 서비스 미사용 (N/A)"

# 내부 변수
vsftpd_installed=false
proftpd_installed=false
declare -a active_services=()
declare -a check_results=()

# -----------------------------
# 1. 패키지 설치 여부 확인 (개선: rpm -q 직접 사용)
# -----------------------------
rpm -q vsftpd >/dev/null 2>&1 && vsftpd_installed=true
rpm -q proftpd >/dev/null 2>&1 && proftpd_installed=true

# -----------------------------
# 2. Systemd 상태 확인 함수 (개선: masked, failed 상태 처리)
# -----------------------------
is_active() {
  local svc=$1
  local state
  state=$(systemctl is-active "$svc" 2>/dev/null || echo "unknown")
  [[ "$state" == "active" ]]
}

is_enabled() {
  local svc=$1
  local state
  state=$(systemctl is-enabled "$svc" 2>/dev/null || echo "unknown")
  # enabled 또는 static이면서 masked가 아닌 경우만 true
  [[ "$state" =~ ^(enabled|static)$ ]] && [[ "$state" != "masked" ]]
}

# -----------------------------
# 3. 실행 중인 서비스 탐지 (개선: 우선순위 로직)
# -----------------------------
# 1순위: 실제로 실행 중(Active)인 서비스
if [[ "$vsftpd_installed" == true ]] && is_active "vsftpd"; then
  active_services+=("vsftpd")
fi
if [[ "$proftpd_installed" == true ]] && is_active "proftpd"; then
  active_services+=("proftpd")
fi

# 2순위: Active는 아니지만 Enabled 상태인 서비스
if [[ "$vsftpd_installed" == true ]] && [[ "${#active_services[@]}" -eq 0 ]] && is_enabled "vsftpd"; then
  active_services+=("vsftpd")
fi
if [[ "$proftpd_installed" == true ]] && [[ "${#active_services[@]}" -eq 0 ]] && is_enabled "proftpd"; then
  active_services+=("proftpd")
fi

# -----------------------------
# 4. 포트 리스닝 추가 확인 (개선: 실제 네트워크 상태 체크)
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
# 5. 1차 판정 (설치/구동 상태 기반)
# -----------------------------
if [[ "${#active_services[@]}" -eq 0 ]]; then
  # 포트는 열려있는데 서비스 상태가 없는 경우 (비정상 상황)
  if [[ "$ftp_port_listening" == true ]]; then
    status="취약"
    current_state="FTP 포트(21) 리스닝 중이나 관리 서비스 미확인 (수동 실행 또는 비정상 상태)"
  # 패키지는 있지만 서비스가 완전히 꺼져있는 경우
  elif [[ "$vsftpd_installed" == true || "$proftpd_installed" == true ]]; then
    status="양호"
    current_state="FTP 패키지는 설치되어 있으나, 서비스가 비활성화 상태임"
  # 완전 미설치
  else
    status="양호"
    current_state="FTP 서비스(vsftpd/proftpd) 미설치 및 미구동"
  fi
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# -----------------------------
# 6. 설정 파일 경로 결정 함수 (개선: 다중 경로 지원)
# -----------------------------
get_vsftpd_conf() {
  if [[ -f "/etc/vsftpd/vsftpd.conf" ]]; then
    echo "/etc/vsftpd/vsftpd.conf"
  elif [[ -f "/etc/vsftpd.conf" ]]; then
    echo "/etc/vsftpd.conf"
  else
    echo ""
  fi
}

get_proftpd_conf() {
  if [[ -f "/etc/proftpd.conf" ]]; then
    echo "/etc/proftpd.conf"
  elif [[ -f "/etc/proftpd/proftpd.conf" ]]; then
    echo "/etc/proftpd/proftpd.conf"
  else
    echo ""
  fi
}

# -----------------------------
# 7. vsftpd 배너 설정 검증 함수 (개선: 값 검증 강화)
# -----------------------------
check_vsftpd_banner() {
  local conf_file=$1
  local conf_content
  local banner_found=false
  
  # 주석 제거 (인라인 주석 포함)
  conf_content="$(grep -vE '^[[:space:]]*#' "$conf_file" | sed 's/#.*$//')"
  
  # ftpd_banner 설정 확인 (값이 있는지 검증)
  if echo "$conf_content" | grep -qE '^[[:space:]]*ftpd_banner[[:space:]]*=[[:space:]]*[^[:space:]]'; then
    banner_found=true
  fi
  
  # banner_file 설정 확인 (파일 경로 유효성 검증)
  if echo "$conf_content" | grep -qE '^[[:space:]]*banner_file[[:space:]]*=[[:space:]]*[^[:space:]]'; then
    local banner_file_path
    banner_file_path=$(echo "$conf_content" | grep -E '^[[:space:]]*banner_file[[:space:]]*=' | head -n1 | cut -d'=' -f2 | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    
    if [[ -n "$banner_file_path" ]] && [[ -f "$banner_file_path" ]]; then
      banner_found=true
    elif [[ -n "$banner_file_path" ]] && [[ ! -f "$banner_file_path" ]]; then
      # 설정은 있지만 파일이 없는 경우
      echo "warn:banner_file 설정됨($banner_file_path)이나 파일 부재"
      return 1
    fi
  fi
  
  if [[ "$banner_found" == true ]]; then
    return 0
  else
    return 1
  fi
}

# -----------------------------
# 8. proftpd 배너 설정 검증 함수 (개선: 버전 노출 검증)
# -----------------------------
check_proftpd_banner() {
  local conf_file=$1
  local conf_content
  local banner_found=false
  
  # 주석 제거 (인라인 주석 포함)
  conf_content="$(grep -vE '^[[:space:]]*#' "$conf_file" | sed 's/#.*$//')"
  
  # ServerIdent off 확인
  if echo "$conf_content" | grep -iE '^[[:space:]]*ServerIdent[[:space:]]+off([[:space:]]|$)' >/dev/null; then
    banner_found=true
  # ServerIdent on "Custom Message" 형태 확인
  elif echo "$conf_content" | grep -iE '^[[:space:]]*ServerIdent[[:space:]]+on[[:space:]]+\"[^\"]+\"' >/dev/null; then
    # 커스텀 메시지 내에 버전 정보 포함 여부 확인 (선택적)
    local ident_msg
    ident_msg=$(echo "$conf_content" | grep -iE '^[[:space:]]*ServerIdent[[:space:]]+on' | grep -oP '"\K[^"]+')
    
    # ProFTPD, 버전 번호 등이 포함되어 있으면 경고
    if echo "$ident_msg" | grep -iE '(proftpd|version|[0-9]+\.[0-9]+)' >/dev/null; then
      echo "warn:ServerIdent 커스텀 메시지에 버전 정보 의심됨"
      return 1
    else
      banner_found=true
    fi
  fi
  
  if [[ "$banner_found" == true ]]; then
    return 0
  else
    return 1
  fi
}

# -----------------------------
# 9. 각 서비스별 점검 수행 (개선: 다중 서비스 지원)
# -----------------------------
has_vulnerability=false
detail_messages=()

for service in "${active_services[@]}"; do
  conf_file=""
  check_result=""
  
  # 설정 파일 경로 결정
  if [[ "$service" == "vsftpd" ]]; then
    conf_file=$(get_vsftpd_conf)
  elif [[ "$service" == "proftpd" ]]; then
    conf_file=$(get_proftpd_conf)
  fi
  
  # 설정 파일 존재 여부 확인
  if [[ -z "$conf_file" ]]; then
    has_vulnerability=true
    detail_messages+=("${service}: 설정 파일 미발견 (기본 배너 노출)")
    continue
  fi
  
  # 설정 파일 읽기 권한 확인
  if [[ ! -r "$conf_file" ]]; then
    status="점검불가"
    current_state="설정 파일($conf_file) 읽기 권한 없음 - root(sudo)로 실행 필요"
    printf "%s\n%s\n" "$status" "$current_state"
    exit 2
  fi
  
  # 배너 설정 검증
  if [[ "$service" == "vsftpd" ]]; then
    check_result=$(check_vsftpd_banner "$conf_file" 2>&1)
    if [[ $? -eq 0 ]]; then
      detail_messages+=("${service}: 배너 설정 적용됨 ✓")
    else
      has_vulnerability=true
      if [[ -n "$check_result" ]]; then
        detail_messages+=("${service}: ${check_result}")
      else
        detail_messages+=("${service}: 배너 설정 미흡 (기본 버전 정보 노출 위험)")
      fi
    fi
  elif [[ "$service" == "proftpd" ]]; then
    check_result=$(check_proftpd_banner "$conf_file" 2>&1)
    if [[ $? -eq 0 ]]; then
      detail_messages+=("${service}: 배너 설정 적용됨 ✓")
    else
      has_vulnerability=true
      if [[ -n "$check_result" ]]; then
        detail_messages+=("${service}: ${check_result}")
      else
        detail_messages+=("${service}: ServerIdent 설정 미흡 (기본 버전 정보 노출 위험)")
      fi
    fi
  fi
done

# -----------------------------
# 10. 최종 결과 판정
# -----------------------------
if [[ "$has_vulnerability" == true ]]; then
  status="취약"
  # 메시지 조합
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

# -----------------------------
# 11. 최종 출력 및 Exit Code (개선: 일관성 확보)
# -----------------------------
printf "%s\n%s\n" "$status" "$current_state"

# Exit code 설정
if [[ "$status" == "취약" ]]; then
  exit 1
elif [[ "$status" == "점검불가" ]]; then
  exit 2
else
  exit 0
fi