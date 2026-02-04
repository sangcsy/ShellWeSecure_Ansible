#!/bin/bash

################################################################################
# KISA 취약점 분석: U-07
# 항목명: 불필요한 계정 제거
# 점검 내용: 시스템 계정 중 불필요한 계정 존재 여부 점검
#           (퇴직, 전직, 휴직, 장기 미사용 계정)
# 판단 기준:
#   양호: 불필요한 계정이 존재하지 않는 경우
#   취약: 불필요한 계정이 존재하는 경우
#   수동 확인 필요: 의심되는 계정 발견, 마지막 로그인 확인 필요
# 점검 대상: /etc/passwd, /var/log/lastlog
# 위험도: 중
################################################################################

# 스크립트 디렉토리
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/common.sh"

# root 권한 확인
check_root

# 점검 코드
CHECK_CODE="U-07"

# 결과 변수
STATUS=""
CURRENT_STATE=""

# 설정 파일 경로
PASSWD_FILE="/etc/passwd"
LASTLOG_FILE="/var/log/lastlog"

# =============================================================================
# 점검 로직
# =============================================================================

if [[ ! -f "$PASSWD_FILE" ]]; then
    STATUS="수동 확인 필요"
    CURRENT_STATE="$PASSWD_FILE 파일을 찾을 수 없습니다."
else
    
    # 분류 배열
    declare -a SYSTEM_ACCOUNTS=()      # uid < 1000인 계정
    declare -a REGULAR_ACCOUNTS=()     # uid >= 1000인 계정
    declare -a NOLOGIN_ACCOUNTS=()     # 로그인 불가능 계정
    declare -a SUSPICIOUS_ACCOUNTS=()  # 의심 계정 (로그인 가능한 시스템 계정)
    
    # 불필요한 기본 계정 목록 (로그인 쉘을 가진 경우 의심)
    declare -a UNNECESSARY_DEFAULTS=(
        "lp"
        "uucp"
        "nuucp"
        "games"
        "news"
        "mail"
        "ftp"
        "postgres"
        "mysql"
        "nobody"
    )
    
    # /etc/passwd 파일 분석
    while IFS=':' read -r username password uid gid gecos home shell; do
        # 공백 라인 또는 주석 스킵
        [[ -z "$username" ]] && continue
        [[ "$username" =~ ^# ]] && continue
        
        # root 계정 제외
        [[ "$username" == "root" ]] && continue
        
        # 로그인 불가능한 셸 확인
        if [[ "$shell" == "/usr/sbin/nologin" ]] || \
           [[ "$shell" == "/sbin/nologin" ]] || \
           [[ "$shell" == "/bin/false" ]] || \
           [[ "$shell" == "/bin/sync" ]] || \
           [[ "$shell" == "/usr/bin/false" ]] || \
           [[ -z "$shell" ]]; then
            NOLOGIN_ACCOUNTS+=("$username")
        else
            # 로그인 가능한 계정
            
            if [[ "$uid" -lt 1000 ]]; then
                # 시스템 계정 (uid < 1000)
                SYSTEM_ACCOUNTS+=("$username:$uid:$shell")
                
                # 의심 계정: 로그인 쉘을 가진 시스템 계정
                if [[ "$shell" == "/bin/bash" ]] || \
                   [[ "$shell" == "/bin/sh" ]] || \
                   [[ "$shell" == "/bin/ksh" ]] || \
                   [[ "$shell" == "/bin/csh" ]] || \
                   [[ "$shell" == "/usr/bin/bash" ]]; then
                    SUSPICIOUS_ACCOUNTS+=("$username(uid=$uid, shell=$shell)")
                fi
            else
                # 일반 사용자 계정 (uid >= 1000)
                REGULAR_ACCOUNTS+=("$username:$uid")
            fi
        fi
    done < "$PASSWD_FILE"
    
    # =============================================================================
    # 최종 판정
    # =============================================================================
    
    TOTAL_ACCOUNTS=$((${#SYSTEM_ACCOUNTS[@]} + ${#REGULAR_ACCOUNTS[@]} + ${#NOLOGIN_ACCOUNTS[@]}))
    SYSTEM_ACCOUNT_COUNT=${#SYSTEM_ACCOUNTS[@]}
    REGULAR_ACCOUNT_COUNT=${#REGULAR_ACCOUNTS[@]}
    SUSPICIOUS_COUNT=${#SUSPICIOUS_ACCOUNTS[@]}
    
    if [[ "$SUSPICIOUS_COUNT" -gt 0 ]]; then
        STATUS="수동 확인 필요"
        SUSPICIOUS_LIST=$(IFS=', '; echo "${SUSPICIOUS_ACCOUNTS[*]}")
        CURRENT_STATE="로그인 쉘을 가진 의심 시스템 계정이 발견되었습니다. 해당 계정: $SUSPICIOUS_LIST (마지막 로그인 시간 및 사용 목적 확인 필요)"
    elif [[ "$REGULAR_ACCOUNT_COUNT" -gt 0 ]]; then
        STATUS="수동 확인 필요"
        CURRENT_STATE="일반 사용자 계정 $REGULAR_ACCOUNT_COUNT개가 존재합니다. 장기 미사용 또는 퇴직/전직 계정 여부 확인이 필요합니다. (lastlog 명령어로 마지막 로그인 시간 확인 권고)"
    else
        # 의심 계정도 없고, 일반 사용자도 없는 경우
        # 시스템 계정만 존재 (대부분은 로그인 불가능 상태)
        NOLOGIN_COUNT=${#NOLOGIN_ACCOUNTS[@]}
        
        if [[ "$SYSTEM_ACCOUNT_COUNT" -eq 0 ]] && [[ "$NOLOGIN_COUNT" -ge 0 ]]; then
            STATUS="양호"
            CURRENT_STATE="불필요한 로그인 가능 계정이 없습니다. (시스템 계정: $NOLOGIN_COUNT개, 모두 로그인 불가)"
        else
            STATUS="양호"
            CURRENT_STATE="불필요한 로그인 가능 계정이 감지되지 않았습니다. (시스템 계정: $SYSTEM_ACCOUNT_COUNT개, 로그인 불가 계정: $NOLOGIN_COUNT개)"
        fi
    fi
fi

# =============================================================================
# 출력
# =============================================================================

output_json "$CHECK_CODE" "$STATUS" "$(escape_json_string "$CURRENT_STATE")"

