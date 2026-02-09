#!/bin/bash

################################################################################
# U-62: 로그인 시 경고 메시지 설정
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

# 1. 서버 로그인 경고 메시지 확인
check_server_banner() {
    local has_vuln=false
    local banner_status=""
    
    # /etc/motd 확인
    if [ -f /etc/motd ]; then
        if [ -s /etc/motd ]; then
            banner_status="${banner_status}[/etc/motd: 설정됨] "
        else
            has_vuln=true
            echo "VULN:/etc/motd: 비어있음"
            return 1
        fi
    else
        has_vuln=true
        echo "VULN:/etc/motd: 파일 없음"
        return 1
    fi
    
    # /etc/issue 확인
    if [ -f /etc/issue ]; then
        if [ -s /etc/issue ]; then
            banner_status="${banner_status}[/etc/issue: 설정됨] "
        else
            has_vuln=true
            echo "VULN:/etc/issue: 비어있음"
            return 1
        fi
    else
        has_vuln=true
        echo "VULN:/etc/issue: 파일 없음"
        return 1
    fi
    
    # /etc/issue.net 확인
    if [ -f /etc/issue.net ]; then
        if [ -s /etc/issue.net ]; then
            banner_status="${banner_status}[/etc/issue.net: 설정됨] "
        else
            has_vuln=true
            echo "VULN:/etc/issue.net: 비어있음"
            return 1
        fi
    else
        has_vuln=true
        echo "VULN:/etc/issue.net: 파일 없음"
        return 1
    fi
    
    if [ "$has_vuln" = false ]; then
        echo "OK:$banner_status"
        return 0
    fi
}

# 2. SSH 배너 확인
check_ssh_banner() {
    local config_file="/etc/ssh/sshd_config"
    
    # SSH 서비스 실행 여부 확인
    if ! systemctl is-active --quiet sshd 2>/dev/null && ! pgrep -x sshd >/dev/null 2>&1; then
        echo "NOT_RUNNING:"
        return 0
    fi
    
    if [ ! -f "$config_file" ]; then
        echo "VULN:SSH: 설정파일 없음"
        return 1
    fi
    
    # Banner 설정 확인
    local banner_line=$(grep -E "^Banner" "$config_file" 2>/dev/null)
    
    if [ -z "$banner_line" ]; then
        echo "VULN:SSH: Banner 미설정"
        return 1
    else
        local banner_file=$(echo "$banner_line" | awk '{print $2}')
        if [ -f "$banner_file" ] && [ -s "$banner_file" ]; then
            echo "OK:SSH Banner: $banner_file 설정됨"
            return 0
        else
            echo "VULN:SSH: Banner 파일($banner_file) 없거나 비어있음"
            return 1
        fi
    fi
}

# 3. Telnet 배너 확인
check_telnet_banner() {
    # Telnet 서비스 실행 여부 확인
    if ! systemctl is-active --quiet telnet.socket 2>/dev/null && \
       ! pgrep -x telnetd >/dev/null 2>&1; then
        echo "NOT_RUNNING:"
        return 0
    fi

    # Telnet 배너는 /etc/issue.net 사용
    if [ -f /etc/issue.net ] && [ -s /etc/issue.net ]; then
        echo "OK:Telnet banner(/etc/issue.net) configured"
        return 0
    else
        echo "VULN:Telnet banner(/etc/issue.net) not configured"
        return 1
    fi
}

# 4. FTP 배너 확인
check_ftp_banner() {
    local has_service=false
    local has_vuln=false
    local ftp_status=""
    
    # vsftpd 확인
    if systemctl is-active --quiet vsftpd 2>/dev/null || pgrep -x vsftpd >/dev/null 2>&1; then
        has_service=true
        local vsftpd_conf="/etc/vsftpd/vsftpd.conf"
        
        if [ -f "$vsftpd_conf" ]; then
            local ftpd_banner=$(grep -E "^ftpd_banner=" "$vsftpd_conf" 2>/dev/null)
            local banner_file=$(grep -E "^banner_file=" "$vsftpd_conf" 2>/dev/null | cut -d= -f2)
            
            if [ -n "$ftpd_banner" ]; then
                ftp_status="[vsftpd: ftpd_banner 설정됨] "
            elif [ -n "$banner_file" ] && [ -f "$banner_file" ] && [ -s "$banner_file" ]; then
                ftp_status="[vsftpd: banner_file 설정됨] "
            else
                has_vuln=true
                echo "VULN:vsftpd: 배너 미설정"
                return 1
            fi
        else
            has_vuln=true
            echo "VULN:vsftpd: 설정파일 없음"
            return 1
        fi
    fi
    
    # proftpd 확인
    if systemctl is-active --quiet proftpd 2>/dev/null || pgrep -x proftpd >/dev/null 2>&1; then
        has_service=true
        local proftpd_conf="/etc/proftpd.conf"
        
        if [ -f "$proftpd_conf" ]; then
            local server_ident=$(grep -E "^ServerIdent" "$proftpd_conf" 2>/dev/null)
            local display_connect=$(grep -E "^DisplayConnect" "$proftpd_conf" 2>/dev/null)
            
            if [ -n "$server_ident" ] || [ -n "$display_connect" ]; then
                ftp_status="${ftp_status}[proftpd: 배너 설정됨] "
            else
                has_vuln=true
                echo "VULN:proftpd: 배너 미설정"
                return 1
            fi
        fi
    fi
    
    if [ "$has_service" = false ]; then
        echo "NOT_RUNNING:"
        return 0
    fi
    
    if [ "$has_vuln" = false ]; then
        echo "OK:$ftp_status"
        return 0
    fi
}

# 5. SMTP 배너 확인
check_smtp_banner() {
    local has_service=false
    local has_vuln=false
    local smtp_status=""
    
    # Postfix 확인
    if systemctl is-active --quiet postfix 2>/dev/null || pgrep -x master >/dev/null 2>&1; then
        has_service=true
        local main_cf="/etc/postfix/main.cf"
        
        if [ -f "$main_cf" ]; then
            local smtpd_banner=$(grep -E "^smtpd_banner" "$main_cf" 2>/dev/null)
            
            if [ -n "$smtpd_banner" ]; then
                if echo "$smtpd_banner" | grep -qE '\$mail_name|\$mail_version'; then
                    has_vuln=true
                    echo "VULN:Postfix: 기본 배너 사용(버전정보 노출)"
                    return 1
                else
                    smtp_status="[Postfix: 커스텀 배너 설정됨] "
                fi
            else
                has_vuln=true
                echo "VULN:Postfix: smtpd_banner 미설정"
                return 1
            fi
        fi
    fi
    
    # Sendmail 확인
    if systemctl is-active --quiet sendmail 2>/dev/null || pgrep -x sendmail >/dev/null 2>&1; then
        has_service=true
        local sendmail_cf="/etc/mail/sendmail.cf"
        
        if [ -f "$sendmail_cf" ]; then
            local greeting=$(grep -E "^O SmtpGreetingMessage" "$sendmail_cf" 2>/dev/null)
            
            if [ -n "$greeting" ]; then
                if echo "$greeting" | grep -qE '\$[jv]'; then
                    has_vuln=true
                    echo "VULN:Sendmail: 기본 배너 사용(버전정보 노출)"
                    return 1
                else
                    smtp_status="${smtp_status}[Sendmail: 커스텀 배너 설정됨] "
                fi
            else
                has_vuln=true
                echo "VULN:Sendmail: 배너 미설정"
                return 1
            fi
        fi
    fi
    
    if [ "$has_service" = false ]; then
        echo "NOT_RUNNING:"
        return 0
    fi
    
    if [ "$has_vuln" = false ]; then
        echo "OK:$smtp_status"
        return 0
    fi
}

# 6. DNS 배너 확인
check_dns_banner() {
    # BIND (named) 확인
    if systemctl is-active --quiet named 2>/dev/null || pgrep -x named >/dev/null 2>&1; then
        local named_conf="/etc/named.conf"
        
        if [ -f "$named_conf" ]; then
            local version_stmt=$(grep -E "version\s+" "$named_conf" 2>/dev/null | grep -v "^#")
            
            if [ -n "$version_stmt" ]; then
                echo "OK:BIND: version 설정됨"
                return 0
            else
                echo "VULN:BIND: version 미설정(버전정보 노출)"
                return 1
            fi
        fi
    else
        echo "NOT_RUNNING:"
        return 0
    fi
}

# 메인 점검 로직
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

# [추가] (QA 반영)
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

# 결과 출력
printf "%s\n%s\n" "$status" "$current_state"
exit 0