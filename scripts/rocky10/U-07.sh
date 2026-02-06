#!/bin/bash

###############################################################################
# U-07: 불필요한 계정 제거
# 점검 내용: 퇴직/전직/휴직 등으로 사용하지 않는 계정 존재 여부 점검
# 판단 기준:
#   - 양호: 불필요한 계정이 존재하지 않는 경우
#   - 취약: 불필요한 계정이 존재하는 경우
###############################################################################

# 출력 형식:
# 첫 줄: 양호/취약/점검불가
# 둘째 줄: 현재 상태 설명

# 1. 기본 시스템 계정 목록 (삭제하면 안 되는 계정)
SYSTEM_ACCOUNTS=(
    "root" "bin" "daemon" "adm" "lp" "sync" "shutdown" "halt" "mail"
    "operator" "games" "ftp" "nobody" "systemd-network" "dbus" "polkitd"
    "sshd" "postfix" "chrony" "systemd-resolve" "systemd-timesync"
    "tss" "cockpit-ws" "cockpit-wsinstance"
)

# 2. 정상 사용자 계정 목록 (현재 사용 중인 계정들을 여기에 추가)
# 실제 운영 환경에서는 이 목록을 관리자가 직접 관리해야 함
VALID_USERS=(
    "admin"
    "operator"
    # 필요한 계정 추가
)

# 3. 90일 이상 로그인하지 않은 계정을 불필요한 계정으로 간주
INACTIVE_DAYS=90

# 불필요한 계정 검출 함수
check_unnecessary_accounts() {
    local unnecessary_accounts=()
    local current_timestamp=$(date +%s)
    local inactive_threshold=$((INACTIVE_DAYS * 86400))  # 90일을 초로 변환
    
    # /etc/passwd에서 UID 1000 이상인 일반 사용자 계정 추출
    while IFS=: read -r username _ uid _ _ homedir shell; do
        # UID 1000 이상 (일반 사용자)
        if [ "$uid" -ge 1000 ] && [ "$uid" -lt 65534 ]; then
            
            # 시스템 계정이 아니고
            if ! [[ " ${SYSTEM_ACCOUNTS[@]} " =~ " ${username} " ]]; then
                
                # 정상 사용자 목록에도 없으면
                if ! [[ " ${VALID_USERS[@]} " =~ " ${username} " ]]; then
                    
                    # 마지막 로그인 시간 확인
                    local last_login=$(lastlog -u "$username" 2>/dev/null | tail -1 | awk '{print $4, $5, $6, $9}')
                    
                    if [[ "$last_login" == "**Never logged in**" ]] || [ -z "$last_login" ]; then
                        # 한 번도 로그인하지 않은 계정
                        unnecessary_accounts+=("$username (로그인 기록 없음)")
                    else
                        # 마지막 로그인 시간 확인
                        local last_login_timestamp=$(date -d "$last_login" +%s 2>/dev/null)
                        
                        if [ -n "$last_login_timestamp" ]; then
                            local inactive_time=$((current_timestamp - last_login_timestamp))
                            
                            if [ $inactive_time -gt $inactive_threshold ]; then
                                local inactive_days=$((inactive_time / 86400))
                                unnecessary_accounts+=("$username (${inactive_days}일 미접속)")
                            fi
                        fi
                    fi
                fi
            fi
        fi
    done < /etc/passwd
    
    # 결과 반환
    if [ ${#unnecessary_accounts[@]} -eq 0 ]; then
        echo "양호"
        echo "불필요한 계정이 존재하지 않음"
    else
        echo "취약"
        echo "불필요한 계정 ${#unnecessary_accounts[@]}개 발견: ${unnecessary_accounts[*]}"
    fi
}

# 점검 실행
if [ ! -f /etc/passwd ]; then
    echo "점검 불가"
    echo "/etc/passwd 파일이 존재하지 않음"
    exit 1
fi

if ! command -v lastlog &> /dev/null; then
    echo "점검 불가"
    echo "lastlog 명령어를 찾을 수 없음"
    exit 1
fi

check_unnecessary_accounts
exit 0