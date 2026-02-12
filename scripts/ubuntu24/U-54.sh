#!/bin/bash

################################################################################
# KISA 취약점 분석: U-54 (Rocky 9) - Improved Version
# 항목명: 암호화되지 않는 FTP 서비스 비활성화
# 점검 내용: 암호화되지 않은 FTP 서비스 비활성화 여부 점검
# 판단 기준:
#   양호: 암호화되지 않은 FTP 서비스가 비활성화된 경우
#   취약: 암호화되지 않은 FTP 서비스가 활성화된 경우
# 위험도: 중 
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
# 2. Systemd 상태 확인 함수 (개선: 정확한 상태 체크)
# -----------------------------
is_active() {
  local svc=$1
  local state
  state=$(systemctl is-active "$svc" 2>/dev/null || echo "inactive")
  [[ "$state" == "active" ]]
}

is_enabled() {
  local svc=$1
  local state
  state=$(systemctl is-enabled "$svc" 2>/dev/null || echo "disabled")
  [[ "$state" =~ ^(enabled|static)$ ]]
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
# 4. 포트 리스닝 추가 확인 (개선: 평문 FTP 포트 체크)
# -----------------------------
plaintext_ftp_listening=false
ftps_listening=false

if command -v ss >/dev/null 2>&1; then
  # 21번 포트: 평문 FTP
  if ss -tlnp 2>/dev/null | grep -qE ':21[[:space:]]'; then
    plaintext_ftp_listening=true
  fi
  # 990번 포트: FTPS (implicit SSL)
  if ss -tlnp 2>/dev/null | grep -qE ':990[[:space:]]'; then
    ftps_listening=true
  fi
elif command -v netstat >/dev/null 2>&1; then
  if netstat -tlnp 2>/dev/null | grep -qE ':21[[:space:]]'; then
    plaintext_ftp_listening=true
  fi
  if netstat -tlnp 2>/dev/null | grep -qE ':990[[:space:]]'; then
    ftps_listening=true
  fi
fi

# -----------------------------
# 5. 1차 판정 (서비스 미사용 시 양호)
# -----------------------------
if [[ "${#active_services[@]}" -eq 0 ]]; then
  # 포트는 열려있는데 서비스 상태가 없는 경우
  if [[ "$plaintext_ftp_listening" == true ]]; then
    status="취약"
    current_state="평문 FTP 포트(21) 리스닝 중이나 관리 서비스 미확인 (수동 실행 또는 비정상 상태)"
    printf "%s\n%s\n" "$status" "$current_state"
    exit 1
  elif [[ "$vsftpd_installed" == true || "$proftpd_installed" == true ]]; then
    status="양호"
    current_state="FTP 패키지는 설치됨, 서비스는 비활성화 상태 (SFTP 또는 FTPS 권장)"
  else
    status="양호"
    current_state="FTP 서비스 미설치 및 미구동 (SFTP 사용 권장)"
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
# 7. vsftpd SSL/TLS 설정 검증 함수 (개선: 강제 설정 확인)
# -----------------------------
check_vsftpd_ssl() {
  local conf_file=$1
  local conf_content
  local ssl_enabled=false
  local force_data_ssl=false
  local force_login_ssl=false
  local ssl_insecure=false
  local warnings=()
  
  # 주석 제거 (줄 시작 주석 + 인라인 주석)
  conf_content="$(grep -vE '^[[:space:]]*#' "$conf_file" | sed 's/#.*$//')"
  
  # ssl_enable 설정 확인 (마지막 설정값 기준)
  local last_ssl_enable
  last_ssl_enable=$(echo "$conf_content" | grep -iE '^[[:space:]]*ssl_enable[[:space:]]*=' | tail -n 1)
  
  if echo "$last_ssl_enable" | grep -iqE '^[[:space:]]*ssl_enable[[:space:]]*=[[:space:]]*YES[[:space:]]*$'; then
    ssl_enabled=true
  fi
  
  # SSL이 활성화된 경우에만 추가 설정 검증
  if [[ "$ssl_enabled" == true ]]; then
    # force_local_data_ssl 확인 (데이터 연결 암호화 강제)
    local last_force_data
    last_force_data=$(echo "$conf_content" | grep -iE '^[[:space:]]*force_local_data_ssl[[:space:]]*=' | tail -n 1)
    
    if echo "$last_force_data" | grep -iqE '^[[:space:]]*force_local_data_ssl[[:space:]]*=[[:space:]]*YES[[:space:]]*$'; then
      force_data_ssl=true
    else
      warnings+=("force_local_data_ssl=YES 미설정 (데이터 연결 평문 가능)")
    fi
    
    # force_local_logins_ssl 확인 (로그인 암호화 강제)
    local last_force_login
    last_force_login=$(echo "$conf_content" | grep -iE '^[[:space:]]*force_local_logins_ssl[[:space:]]*=' | tail -n 1)
    
    if echo "$last_force_login" | grep -iqE '^[[:space:]]*force_local_logins_ssl[[:space:]]*=[[:space:]]*YES[[:space:]]*$'; then
      force_login_ssl=true
    else
      warnings+=("force_local_logins_ssl=YES 미설정 (로그인 평문 가능)")
    fi
    
    # 취약한 SSL/TLS 버전 사용 확인
    local ssl_sslv2 ssl_sslv3
    ssl_sslv2=$(echo "$conf_content" | grep -iE '^[[:space:]]*ssl_sslv2[[:space:]]*=' | tail -n 1)
    ssl_sslv3=$(echo "$conf_content" | grep -iE '^[[:space:]]*ssl_sslv3[[:space:]]*=' | tail -n 1)
    
    if echo "$ssl_sslv2" | grep -iqE '^[[:space:]]*ssl_sslv2[[:space:]]*=[[:space:]]*YES[[:space:]]*$'; then
      ssl_insecure=true
      warnings+=("ssl_sslv2=YES 설정됨 (취약한 프로토콜)")
    fi
    
    if echo "$ssl_sslv3" | grep -iqE '^[[:space:]]*ssl_sslv3[[:space:]]*=[[:space:]]*YES[[:space:]]*$'; then
      ssl_insecure=true
      warnings+=("ssl_sslv3=YES 설정됨 (취약한 프로토콜)")
    fi
  fi
  
  # 결과 판정
  if [[ "$ssl_enabled" == false ]]; then
    echo "fail:SSL/TLS 암호화 비활성화 (ssl_enable=YES 미설정)"
    return 1
  elif [[ "$force_data_ssl" == false ]] || [[ "$force_login_ssl" == false ]]; then
    # SSL은 활성화됐지만 강제 설정이 없으면 취약
    local warn_msg="SSL 활성화되었으나 강제 설정 미흡"
    for w in "${warnings[@]}"; do
      warn_msg+=", $w"
    done
    echo "fail:$warn_msg"
    return 1
  elif [[ "$ssl_insecure" == true ]]; then
    # 강제 설정은 있지만 취약한 프로토콜 사용
    local warn_msg="SSL 강제 설정됨이나 취약한 프로토콜 사용"
    for w in "${warnings[@]}"; do
      warn_msg+=", $w"
    done
    echo "warn:$warn_msg"
    return 2  # 부분 취약
  else
    # 완전한 SSL/TLS 설정
    echo "pass:SSL/TLS 암호화 완전히 활성화됨 (강제 설정 포함)"
    return 0
  fi
}

# -----------------------------
# 8. proftpd SSL/TLS 설정 검증 함수 (개선: TLSRequired 확인)
# -----------------------------
check_proftpd_ssl() {
  local conf_file=$1
  local conf_content
  local tls_enabled=false
  local tls_required=false
  local tls_insecure=false
  local warnings=()
  
  # 주석 제거 (줄 시작 주석 + 인라인 주석)
  conf_content="$(grep -vE '^[[:space:]]*#' "$conf_file" | sed 's/#.*$//')"
  
  # TLSEngine 설정 확인 (마지막 설정값 기준)
  local last_tls_engine
  last_tls_engine=$(echo "$conf_content" | grep -iE '^[[:space:]]*TLSEngine[[:space:]]+' | tail -n 1)
  
  if echo "$last_tls_engine" | grep -iqE '^[[:space:]]*TLSEngine[[:space:]]+on([[:space:]]|$)'; then
    tls_enabled=true
  fi
  
  # TLS가 활성화된 경우에만 추가 설정 검증
  if [[ "$tls_enabled" == true ]]; then
    # TLSRequired 확인 (평문 연결 차단)
    local last_tls_required
    last_tls_required=$(echo "$conf_content" | grep -iE '^[[:space:]]*TLSRequired[[:space:]]+' | tail -n 1)
    
    if echo "$last_tls_required" | grep -iqE '^[[:space:]]*TLSRequired[[:space:]]+on([[:space:]]|$)'; then
      tls_required=true
    else
      warnings+=("TLSRequired on 미설정 (평문 연결 가능)")
    fi
    
    # 취약한 프로토콜 버전 확인
    local tls_protocol
    tls_protocol=$(echo "$conf_content" | grep -iE '^[[:space:]]*TLSProtocol[[:space:]]+' | tail -n 1)
    
    # SSLv2, SSLv3, TLSv1.0 사용 여부 확인
    if echo "$tls_protocol" | grep -iqE '(SSLv2|SSLv3|TLSv1\.0)'; then
      tls_insecure=true
      warnings+=("취약한 TLS 프로토콜 사용 (SSLv2/SSLv3/TLSv1.0)")
    fi
  fi
  
  # 결과 판정
  if [[ "$tls_enabled" == false ]]; then
    echo "fail:TLS 암호화 비활성화 (TLSEngine on 미설정)"
    return 1
  elif [[ "$tls_required" == false ]]; then
    # TLS는 활성화됐지만 강제 설정이 없으면 취약
    local warn_msg="TLS 활성화되었으나 강제 설정 미흡"
    for w in "${warnings[@]}"; do
      warn_msg+=", $w"
    done
    echo "fail:$warn_msg"
    return 1
  elif [[ "$tls_insecure" == true ]]; then
    # 강제 설정은 있지만 취약한 프로토콜 사용
    local warn_msg="TLS 강제 설정됨이나 취약한 프로토콜 사용"
    for w in "${warnings[@]}"; do
      warn_msg+=", $w"
    done
    echo "warn:$warn_msg"
    return 2  # 부분 취약
  else
    # 완전한 TLS 설정
    echo "pass:TLS 암호화 완전히 활성화됨 (강제 설정 포함)"
    return 0
  fi
}

# -----------------------------
# 9. 각 서비스별 점검 수행 (개선: 다중 서비스 지원)
# -----------------------------
has_vulnerability=false
has_partial_vulnerability=false
detail_messages=()

for service in "${active_services[@]}"; do
  conf_file=""
  check_result=""
  result_code=0
  
  # 설정 파일 경로 결정
  if [[ "$service" == "vsftpd" ]]; then
    conf_file=$(get_vsftpd_conf)
  elif [[ "$service" == "proftpd" ]]; then
    conf_file=$(get_proftpd_conf)
  fi
  
  # 설정 파일 존재 여부 확인
  if [[ -z "$conf_file" ]]; then
    has_vulnerability=true
    detail_messages+=("${service}: 설정 파일 미발견 (기본 평문 전송)")
    continue
  fi
  
  # 설정 파일 읽기 권한 확인
  if [[ ! -r "$conf_file" ]]; then
    status="점검불가"
    current_state="설정 파일($conf_file) 읽기 권한 없음 - root(sudo)로 실행 필요"
    printf "%s\n%s\n" "$status" "$current_state"
    exit 2
  fi
  
  # SSL/TLS 설정 검증
  if [[ "$service" == "vsftpd" ]]; then
    check_result=$(check_vsftpd_ssl "$conf_file")
    result_code=$?
  elif [[ "$service" == "proftpd" ]]; then
    check_result=$(check_proftpd_ssl "$conf_file")
    result_code=$?
  fi
  
  # 결과 코드별 처리
  result_type="${check_result%%:*}"
  result_msg="${check_result#*:}"
  
  case "$result_code" in
    0)  # 완전 양호
      detail_messages+=("${service}: ${result_msg} ✓")
      ;;
    1)  # 취약
      has_vulnerability=true
      detail_messages+=("${service}: ${result_msg} ✗")
      ;;
    2)  # 부분 취약 (경고)
      has_partial_vulnerability=true
      detail_messages+=("${service}: ${result_msg} ⚠")
      ;;
  esac
done

# -----------------------------
# 10. 최종 결과 판정
# -----------------------------
if [[ "$has_vulnerability" == true ]]; then
  status="취약"
  current_state="FTP 서비스 구동 중, 암호화 설정 미흡: "
  for msg in "${detail_messages[@]}"; do
    current_state+="${msg} | "
  done
  current_state="${current_state% | }"
elif [[ "$has_partial_vulnerability" == true ]]; then
  # 부분 취약 - 암호화는 되어있지만 취약한 프로토콜 사용
  status="취약"
  current_state="FTP 서비스 구동 중, 취약한 암호화 프로토콜 사용: "
  for msg in "${detail_messages[@]}"; do
    current_state+="${msg} | "
  done
  current_state="${current_state% | }"
else
  status="양호"
  current_state="FTP 서비스 구동 중, 모든 서비스의 암호화 설정(SSL/TLS) 완전히 활성화됨"
  if [[ "${#detail_messages[@]}" -gt 0 ]]; then
    current_state+=" ("
    for msg in "${detail_messages[@]}"; do
      current_state+="${msg}, "
    done
    current_state="${current_state%, })"
  fi
fi

# 포트 리스닝 추가 정보
if [[ "$plaintext_ftp_listening" == true ]]; then
  current_state+=" [평문 FTP 포트(21) 리스닝 중]"
fi
if [[ "$ftps_listening" == true ]]; then
  current_state+=" [FTPS 포트(990) 리스닝 중]"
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