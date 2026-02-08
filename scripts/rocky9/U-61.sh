#!/bin/bash

################################################################################
# U-61: SNMP Access Control 설정
# 점검 내용: SNMP 접근 제어 설정 여부 점검
# 판단 기준:
#   양호: SNMP 서비스가 비활성화되어 있거나, 활성화 시 적절한 접근 제어 설정이 되어 있는 경우
#   취약: SNMP 서비스가 활성화되어 있으나 접근 제어 설정이 없거나 불충분한 경우
# 위험도: 상
################################################################################

status="양호"
current_state=""
vuln_reasons=""

# SNMP 서비스 실행 여부 확인 함수
check_snmp_service() {
    # systemd 기반 서비스 확인
    if systemctl list-unit-files 2>/dev/null | grep -q "snmpd.service"; then
        if systemctl is-active --quiet snmpd 2>/dev/null; then
            return 0  # 실행 중
        else
            return 1  # 설치되어 있지만 실행 중 아님
        fi
    fi
    
    # 프로세스 확인
    if pgrep -x snmpd >/dev/null 2>&1; then
        return 0  # 실행 중
    fi
    
    return 2  # 설치되어 있지 않음
}

# SNMP 설정 파일 접근 제어 확인 함수
check_snmp_access_control() {
    local config_file="/etc/snmp/snmpd.conf"
    
    if [ ! -f "$config_file" ]; then
        echo "CONFIG_NOT_FOUND"
        return 1
    fi
    
    # 주석/빈줄 제거 + inline 주석 제거 (QA 반영)
    local active_config=$(sed -e 's/#.*//' -e '/^[[:space:]]*$/d' "$config_file")
    
    # 취약점 체크용 변수
    local has_vulnerable=false
    local has_control=false
    local vulnerable_items=""
    local control_items=""
    
    # 1. rocommunity/rwcommunity IP 제한 없는 설정 확인 (취약점 우선 체크)
    while IFS= read -r line; do
        if echo "$line" | grep -E "^rocommunity" >/dev/null; then
            # rocommunity [community] [source] [oid] 형식
            # source가 없거나 default/localhost가 아닌 경우 취약
            local word_count=$(echo "$line" | wc -w)
            local second_word=$(echo "$line" | awk '{print $2}')
            local third_word=$(echo "$line" | awk '{print $3}')
            
            if [ "$word_count" -eq 2 ]; then
                # rocommunity public (IP 제한 없음)
                has_vulnerable=true
                vulnerable_items="${vulnerable_items}[rocommunity '$second_word' without IP restriction] "
            elif [ "$word_count" -ge 3 ]; then
                # rocommunity public default 또는 IP 주소 있음
                if [[ "$third_word" == "default" ]]; then
                    has_vulnerable=true
                    vulnerable_items="${vulnerable_items}[rocommunity '$second_word' with 'default' (all hosts)] "
                else
                    # IP 제한이 있는 경우
                    has_control=true
                    control_items="${control_items}[rocommunity with IP restriction: $third_word] "
                fi
            fi
        fi
        
        if echo "$line" | grep -E "^rwcommunity" >/dev/null; then
            local word_count=$(echo "$line" | wc -w)
            local second_word=$(echo "$line" | awk '{print $2}')
            local third_word=$(echo "$line" | awk '{print $3}')
            
            if [ "$word_count" -eq 2 ]; then
                has_vulnerable=true
                vulnerable_items="${vulnerable_items}[rwcommunity '$second_word' without IP restriction] "
            elif [ "$word_count" -ge 3 ]; then
                if [[ "$third_word" == "default" ]]; then
                    has_vulnerable=true
                    vulnerable_items="${vulnerable_items}[rwcommunity '$second_word' with 'default' (all hosts)] "
                else
                    has_control=true
                    control_items="${control_items}[rwcommunity with IP restriction: $third_word] "
                fi
            fi
        fi
    done <<< "$active_config"

    # [추가] SNMPv3 사용자 기반 접근 제어 확인 (QA 반영)
    if echo "$active_config" | grep -E "^(createUser|rouser|rwuser)" >/dev/null; then
        has_control=true
        control_items="${control_items}[SNMPv3 user-based access control configured] "
    fi
    
    # 2. com2sec 지시자 확인 (IP 기반 접근 제어)
    if echo "$active_config" | grep -E "^com2sec" >/dev/null; then
        # com2sec에 default나 0.0.0.0 같은 취약한 설정이 있는지 확인
        if echo "$active_config" | grep -E "^com2sec.*\s+(default|0\.0\.0\.0)" >/dev/null; then
            has_vulnerable=true
            vulnerable_items="${vulnerable_items}[com2sec allows all hosts] "
        else
            has_control=true
            control_items="${control_items}[com2sec configured] "
        fi
    fi
    
    # 3. access 지시자 확인 (접근 권한 제어)
    if echo "$active_config" | grep -E "^access" >/dev/null; then
        has_control=true
        control_items="${control_items}[access control configured] "
    fi
    
    # 4. agentaddress 확인 (특정 인터페이스/IP만 바인딩)
    local agent_address=$(echo "$active_config" | grep -E "^agentaddress")
    if [ -n "$agent_address" ]; then
        # 모든 인터페이스에 바인딩 (0.0.0.0 또는 ::)
        if echo "$agent_address" | grep -E "(udp:161|0\.0\.0\.0:161|::)" >/dev/null && \
           ! echo "$agent_address" | grep -E "(127\.0\.0\.1|localhost)" >/dev/null; then
            has_vulnerable=true
            vulnerable_items="${vulnerable_items}[listening on all interfaces] "
        # localhost만 허용
        elif echo "$agent_address" | grep -E "(127\.0\.0\.1|localhost)" >/dev/null; then
            has_control=true
            control_items="${control_items}[listening on localhost only] "
        # 특정 IP만 바인딩
        else
            has_control=true
            control_items="${control_items}[listening on specific IP] "
        fi
    fi
    
    # 결과 반환 (취약점이 하나라도 있으면 취약)
    if [ "$has_vulnerable" = true ]; then
        echo "VULNERABLE:${vulnerable_items}"
        return 1
    elif [ "$has_control" = true ]; then
        echo "CONTROLLED:${control_items}"
        return 0
    else
        echo "NO_CONFIG"
        return 1
    fi
}

# 메인 로직
check_snmp_service
service_status=$?

case $service_status in
    2)
        # SNMP 서비스가 설치되지 않음
        status="양호"
        current_state="SNMP 서비스 미설치"
        ;;
    1)
        # SNMP 서비스가 설치되어 있지만 실행 중이 아님
        status="양호"
        current_state="SNMP 서비스 설치되어 있으나 비활성화 상태"
        ;;
    0)
        # SNMP 서비스가 실행 중 - 접근 제어 확인 필요
        access_control_result=$(check_snmp_access_control)
        ac_status=$?
        
        if [ "$access_control_result" = "CONFIG_NOT_FOUND" ]; then
            status="점검 불가"
            current_state="SNMP 서비스 실행 중이나 설정 파일(/etc/snmp/snmpd.conf) 없음"
        elif [ $ac_status -eq 0 ]; then
            # 접근 제어가 적절하게 설정되어 있음
            status="양호"
            detail="${access_control_result#*:}"
            current_state="SNMP 접근 제어 설정 양호: ${detail}"
        else
            # 취약한 설정이 존재함
            status="취약"
            detail="${access_control_result#*:}"
            
            if [ "$access_control_result" = "NO_CONFIG" ]; then
                current_state="SNMP 서비스 실행 중이나 접근 제어 설정 없음"
            else
                current_state="취약한 SNMP 설정 발견: ${detail}"
            fi
        fi
        ;;
esac

# 결과 출력
printf "%s\n%s\n" "$status" "$current_state"
exit 0