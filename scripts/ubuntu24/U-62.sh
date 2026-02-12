#!/bin/bash

################################################################################
# KISA 취약점 분석: U-62 (Ubuntu 24 전용)
# 항목명: 로그인 시 경고 메시지 설정
# 점검 내용: 서버 및 서비스에 로그온 시 경고 메시지 출력 여부 점검
# 판단 기준:
#   양호: 서버 및 Telnet, FTP, SMTP, DNS 서비스에 로그온 시 경고 메시지가 설정된 경우
#   취약: 서버 및 Telnet, FTP, SMTP, DNS 서비스에 로그온 시 경고 메시지가 설정되어 있지 않은 경우
# 위험도: 하
################################################################################

status="양호"
current_state=""
vuln_reasons=""
checked_items=0
vuln_count=0

# -----------------------------
# 1. 서버 로그인 경고 메시지 확인
# -----------------------------
check_server_banner() {
  local banner_status=""

  if [ -f /etc/motd ]; then
    if [ -s /etc/motd ]; then
      banner_status="${banner_status}[/etc/motd: 설정됨] "
    else
      echo "VULN:/etc/motd: 비어있음"
      return 1
    fi
  else
    echo "VULN:/etc/motd: 파일 없음"
    return 1
  fi

  if [ -f /etc/issue ]; then
    if [ -s /etc/issue ]; then
      banner_status="${banner_status}[/etc/issue: 설정됨] "
    else
      echo "VULN:/etc/issue: 비어있음"
      return 1
    fi
  else
    echo "VULN:/etc/issue: 파일 없음"
    return 1
  fi

  if [ -f /etc/issue.net ]; then
    if [ -s /etc/issue.net ]; then
      banner_status="${banner_status}[/etc/issue.net: 설정됨] "
    else
      echo "VULN:/etc/issue.net: 비어있음"
      return 1
    fi
  else
    echo "VULN:/etc/issue.net: 파일 없음"
    return 1
  fi

  echo "OK:$banner_status"
  return 0
}

# -----------------------------
# 2. SSH 배너 확인
# -----------------------------
check_ssh_banner() {
  local config_file="/etc/ssh/sshd_config"

  # Ubuntu 유닛명 ssh/sshd 차이 보완 + 프로세스 보조
  if ! systemctl is-active --quiet ssh 2>/dev/null && \
     ! systemctl is-active --quiet sshd 2>/dev/null && \
     ! pgrep -x sshd >/dev/null 2>&1; then
    echo "NOT_RUNNING:"
    return 0
  fi

  if [ ! -f "$config_file" ]; then
    echo "VULN:SSH: 설정파일 없음"
    return 1
  fi

  local banner_line
  banner_line=$(grep -E "^[[:space:]]*Banner[[:space:]]+" "$config_file" 2>/dev/null | tail -n 1)

  if [ -z "$banner_line" ]; then
    echo "VULN:SSH: Banner 미설정"
    return 1
  fi

  local banner_file
  banner_file=$(echo "$banner_line" | awk '{print $2}')

  if [ -f "$banner_file" ] && [ -s "$banner_file" ]; then
    echo "OK:SSH Banner: $banner_file 설정됨"
    return 0
  else
    echo "VULN:SSH: Banner 파일($banner_file) 없거나 비어있음"
    return 1
  fi
}

# -----------------------------
# 3. Telnet 배너 확인
# -----------------------------
check_telnet_banner() {
  if ! systemctl is-active --quiet telnet.socket 2>/dev/null && \
     ! systemctl is-active --quiet telnet.service 2>/dev/null && \
     ! pgrep -x telnetd >/dev/null 2>&1; then
    echo "NOT_RUNNING:"
    return 0
  fi

  if [ -f /etc/issue.net ] && [ -s /etc/issue.net ]; then
    echo "OK:Telnet banner(/etc/issue.net) configured"
    return 0
  else
    echo "VULN:Telnet banner(/etc/issue.net) not configured"
    return 1
  fi
}

# -----------------------------
# 4. FTP 배너 확인
# -----------------------------
check_ftp_banner() {
  local has_service=false
  local ftp_status=""

  # vsftpd
  if systemctl is-active --quiet vsftpd 2>/dev/null || pgrep -x vsftpd >/dev/null 2>&1; then
    has_service=true
    local vsftpd_conf=""
    if [ -f "/etc/vsftpd.conf" ]; then
      vsftpd_conf="/etc/vsftpd.conf"
    else
      vsftpd_conf="/etc/vsftpd/vsftpd.conf"
    fi

    if [ -f "$vsftpd_conf" ]; then
      local ftpd_banner
      ftpd_banner=$(grep -E "^[[:space:]]*ftpd_banner[[:space:]]*=" "$vsftpd_conf" 2>/dev/null | tail -n 1)
      local banner_file
      banner_file=$(grep -E "^[[:space:]]*banner_file[[:space:]]*=" "$vsftpd_conf" 2>/dev/null | tail -n 1 | cut -d= -f2 | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')

      if [ -n "$ftpd_banner" ]; then
        ftp_status="[vsftpd: ftpd_banner 설정됨] "
      elif [ -n "$banner_file" ] && [ -f "$banner_file" ] && [ -s "$banner_file" ]; then
        ftp_status="[vsftpd: banner_file 설정됨] "
      else
        echo "VULN:vsftpd: 배너 미설정"
        return 1
      fi
    else
      echo "VULN:vsftpd: 설정파일 없음($vsftpd_conf)"
      return 1
    fi
  fi

  # proftpd
  if systemctl is-active --quiet proftpd 2>/dev/null || pgrep -x proftpd >/dev/null 2>&1; then
    has_service=true
    local proftpd_conf=""
    if [ -f "/etc/proftpd/proftpd.conf" ]; then
      proftpd_conf="/etc/proftpd/proftpd.conf"
    else
      proftpd_conf="/etc/proftpd.conf"
    fi

    if [ -f "$proftpd_conf" ]; then
      local server_ident display_connect
      server_ident=$(grep -E "^[[:space:]]*ServerIdent" "$proftpd_conf" 2>/dev/null | tail -n 1)
      display_connect=$(grep -E "^[[:space:]]*DisplayConnect" "$proftpd_conf" 2>/dev/null | tail -n 1)

      if [ -n "$server_ident" ] || [ -n "$display_connect" ]; then
        ftp_status="${ftp_status}[proftpd: 배너 설정됨] "
      else
        echo "VULN:proftpd: 배너 미설정"
        return 1
      fi
    else
      echo "VULN:proftpd: 설정파일 없음($proftpd_conf)"
      return 1
    fi
  fi

  if [ "$has_service" = false ]; then
    echo "NOT_RUNNING:"
    return 0
  fi

  echo "OK:$ftp_status"
  return 0
}

# -----------------------------
# 5. SMTP 배너 확인
# -----------------------------
check_smtp_banner() {
  local has_service=false
  local smtp_status=""

  # Postfix
  if systemctl is-active --quiet postfix 2>/dev/null || pgrep -x master >/dev/null 2>&1; then
    has_service=true
    local main_cf="/etc/postfix/main.cf"

    if [ -f "$main_cf" ]; then
      local smtpd_banner
      smtpd_banner=$(grep -E "^[[:space:]]*smtpd_banner" "$main_cf" 2>/dev/null | tail -n 1)

      if [ -n "$smtpd_banner" ]; then
        if echo "$smtpd_banner" | grep -qE '\$mail_name|\$mail_version'; then
          echo "VULN:Postfix: 기본 배너 사용(버전정보 노출)"
          return 1
        else
          smtp_status="[Postfix: 커스텀 배너 설정됨] "
        fi
      else
        echo "VULN:Postfix: smtpd_banner 미설정"
        return 1
      fi
    else
      echo "VULN:Postfix: 설정파일 없음(/etc/postfix/main.cf)"
      return 1
    fi
  fi

  # Sendmail(우분투에서 흔치 않지만 유지)
  if systemctl is-active --quiet sendmail 2>/dev/null || pgrep -x sendmail >/dev/null 2>&1; then
    has_service=true
    local sendmail_cf="/etc/mail/sendmail.cf"

    if [ -f "$sendmail_cf" ]; then
      local greeting
      greeting=$(grep -E "^[[:space:]]*O[[:space:]]+SmtpGreetingMessage" "$sendmail_cf" 2>/dev/null | tail -n 1)

      if [ -n "$greeting" ]; then
        if echo "$greeting" | grep -qE '\$[jv]'; then
          echo "VULN:Sendmail: 기본 배너 사용(버전정보 노출)"
          return 1
        else
          smtp_status="${smtp_status}[Sendmail: 커스텀 배너 설정됨] "
        fi
      else
        echo "VULN:Sendmail: 배너 미설정"
        return 1
      fi
    else
      echo "VULN:Sendmail: 설정파일 없음(/etc/mail/sendmail.cf)"
      return 1
    fi
  fi

  if [ "$has_service" = false ]; then
    echo "NOT_RUNNING:"
    return 0
  fi

  echo "OK:$smtp_status"
  return 0
}

# -----------------------------
# 6. DNS 배너 확인 (Ubuntu: bind9 + /etc/bind/named.conf*)
# -----------------------------
check_dns_banner() {
  # Ubuntu는 bind9.service가 일반적, 프로세스 named 보조
  if ! systemctl is-active --quiet bind9 2>/dev/null && \
     ! systemctl is-active --quiet named 2>/dev/null && \
     ! pgrep -x named >/dev/null 2>&1; then
    echo "NOT_RUNNING:"
    return 0
  fi

  # Ubuntu 설정 파일 후보
  local candidates=(
    "/etc/bind/named.conf"
    "/etc/bind/named.conf.options"
    "/etc/bind/named.conf.local"
    "/etc/named.conf"
  )

  local found_conf=""
  for f in "${candidates[@]}"; do
    if [ -f "$f" ]; then
      found_conf="$f"
      break
    fi
  done

  if [ -z "$found_conf" ]; then
    echo "VULN:BIND: 설정파일 미발견(/etc/bind/* 또는 /etc/named.conf)"
    return 1
  fi

  # version "..." 또는 version none; 형태를 찾으면 "설정됨"으로 처리
  # (include 구조 완전 파싱은 U-62 범위를 넘으므로 최소 탐지만)
  if grep -E "^[[:space:]]*version[[:space:]]+" "$found_conf" 2>/dev/null | grep -vE '^[[:space:]]*#' >/dev/null; then
    echo "OK:BIND: version 설정됨 (${found_conf})"
    return 0
  else
    echo "VULN:BIND: version 미설정(버전정보 노출 가능) (${found_conf})"
    return 1
  fi
}

# -----------------------------
# 메인 점검 로직
# -----------------------------
all_ok_status=""

# 1. 서버 배너 확인
server_result=$(check_server_banner)
checked_items=$((checked_items + 1))
if echo "$server_result" | grep -q "^VULN:"; then
  status="취약"
  vuln_reasons="${vuln_reasons}[${server_result#VULN:}] "
  vuln_count=$((vuln_count + 1))
elif echo "$server_result" | grep -q "^OK:"; then
  all_ok_status="${all_ok_status}${server_result#OK:}"
fi

# 2. SSH 배너 확인
ssh_result=$(check_ssh_banner)
if [ "$ssh_result" != "NOT_RUNNING:" ]; then
  checked_items=$((checked_items + 1))
  if echo "$ssh_result" | grep -q "^VULN:"; then
    status="취약"
    vuln_reasons="${vuln_reasons}[${ssh_result#VULN:}] "
    vuln_count=$((vuln_count + 1))
  elif echo "$ssh_result" | grep -q "^OK:"; then
    all_ok_status="${all_ok_status}[${ssh_result#OK:}] "
  fi
fi

# 3. Telnet 배너 확인
telnet_result=$(check_telnet_banner)
if [ "$telnet_result" != "NOT_RUNNING:" ]; then
  checked_items=$((checked_items + 1))
  if echo "$telnet_result" | grep -q "^VULN:"; then
    status="취약"
    vuln_reasons="${vuln_reasons}[${telnet_result#VULN:}] "
    vuln_count=$((vuln_count + 1))
  elif echo "$telnet_result" | grep -q "^OK:"; then
    all_ok_status="${all_ok_status}[${telnet_result#OK:}] "
  fi
fi

# 4. FTP 배너 확인
ftp_result=$(check_ftp_banner)
if [ "$ftp_result" != "NOT_RUNNING:" ]; then
  checked_items=$((checked_items + 1))
  if echo "$ftp_result" | grep -q "^VULN:"; then
    status="취약"
    vuln_reasons="${vuln_reasons}[${ftp_result#VULN:}] "
    vuln_count=$((vuln_count + 1))
  elif echo "$ftp_result" | grep -q "^OK:"; then
    all_ok_status="${all_ok_status}${ftp_result#OK:}"
  fi
fi

# 5. SMTP 배너 확인
smtp_result=$(check_smtp_banner)
if [ "$smtp_result" != "NOT_RUNNING:" ]; then
  checked_items=$((checked_items + 1))
  if echo "$smtp_result" | grep -q "^VULN:"; then
    status="취약"
    vuln_reasons="${vuln_reasons}[${smtp_result#VULN:}] "
    vuln_count=$((vuln_count + 1))
  elif echo "$smtp_result" | grep -q "^OK:"; then
    all_ok_status="${all_ok_status}${smtp_result#OK:}"
  fi
fi

# 6. DNS 배너 확인
dns_result=$(check_dns_banner)
if [ "$dns_result" != "NOT_RUNNING:" ]; then
  checked_items=$((checked_items + 1))
  if echo "$dns_result" | grep -q "^VULN:"; then
    status="취약"
    vuln_reasons="${vuln_reasons}[${dns_result#VULN:}] "
    vuln_count=$((vuln_count + 1))
  elif echo "$dns_result" | grep -q "^OK:"; then
    all_ok_status="${all_ok_status}[${dns_result#OK:}] "
  fi
fi

# 최종 결과 생성
if [ "$checked_items" -eq 0 ]; then
  status="점검 불가"
  current_state="점검 대상 서비스 및 설정 파일 없음"
elif [ "$status" = "양호" ]; then
  current_state="모든 서비스 경고 메시지 설정 양호: ${all_ok_status}"
else
  current_state="경고 메시지 미설정 항목(${vuln_count}개) 발견:${vuln_reasons}"
fi

printf "%s\n%s\n" "$status" "$current_state"
exit 0
