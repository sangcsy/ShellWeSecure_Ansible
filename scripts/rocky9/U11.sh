#!/bin/bash

################################################################################
# KISA 취약점 분석: U-11
# 항목명: 사용자 shell 점검
# 점검 내용: 로그인이 불필요한 계정에 쉘 부여 여부 점검
# 판단 기준:
#   양호: 로그인 불필요 계정에 /bin/false 또는 /sbin/nologin 쉘이 부여된 경우
#   취약: 로그인 불필요 계정에 /bin/bash 등 쉘이 부여된 경우
# 점검 대상: /etc/passwd
# 위험도: 상
################################################################################

# 스크립트 디렉토리
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/common.sh"

# root 권한 확인
check_root

# 점검 코드
CHECK_CODE="U-11"

# 결과 변수
STATUS=""
CURRENT_STATE=""

# 설정 파일 경로
PASSWD_FILE="/etc/passwd"

# =============================================================================
# 로그인이 불필요한 시스템 계정 목록
# =============================================================================
declare -a NOLOGIN_ACCOUNTS=(
    "adm"           # 시스템 관리 계정
    "sys"           # 시스템 계정
    "daemon"        # 데몬 계정
    "lp"            # 프린팅 계정
    "mail"          # 메일 계정
    "uucp"          # UUCP 통신
    "nuucp"         # UUCP 통신
    "games"         # 게임 계정
    "news"          # 뉴스 계정
    "bin"           # 바이너리 계정
    "nobody"        # 권한 없는 사용자
    "postgres"      # PostgreSQL 데이터베이스
    "mysql"         # MySQL 데이터베이스
    "http"          # HTTP 웹 서버
    "www-data"      # 웹 서버
    "www"           # 웹 서버
    "ftp"           # FTP 계정
    "ntp"           # NTP 서버
    "snmp"          # SNMP 계정
    "nscd"          # 네임서버 캐시
    "vcsa"          # 콘솔 계정
    "rpc"           # RPC 계정
    "rpcuser"       # RPC 사용자
    "nfsnobody"     # NFS 계정
    "sshd"          # SSH 데몬
    "named"         # DNS 서버
    "avahi"         # Avahi 서비스
    "colord"        # 색상 관리
    "dbus"          # D-Bus 시스템
    "git"           # Git 계정
    "mongodb"       # MongoDB 데이터베이스
    "redis"         # Redis 캐시
    "memcached"     # Memcached
    "rabbitmq"      # RabbitMQ 메시지 브로커
    "docker"        # Docker 계정
    "statd"         # NFS 통계
    "unbound"       # DNS 리졸버
)

# =============================================================================
# 점검 로직
# =============================================================================

if [[ ! -f "$PASSWD_FILE" ]]; then
    STATUS="수동 확인 필요"
    CURRENT_STATE="$PASSWD_FILE 파일을 찾을 수 없습니다."
else
    
    declare -a IMPROPER_SHELL_ACCOUNTS=()  # 부적절한 쉘을 가진 계정
    declare -a PROPER_SHELL_ACCOUNTS=()    # 적절한 쉘을 가진 계정
    
    # /etc/passwd 파일 분석
    # 형식: username:password:uid:gid:gecos:home:shell
    while IFS=':' read -r username password uid gid gecos home shell; do
        # 공백 라인 또는 주석 스킵
        [[ -z "$username" ]] && continue
        [[ "$username" =~ ^# ]] && continue
        
        # root 계정 제외
        [[ "$username" == "root" ]] && continue
        
        # 로그인 불필요 계정인지 확인
        is_nologin_account=false
        for nologin_acc in "${NOLOGIN_ACCOUNTS[@]}"; do
            if [[ "$username" == "$nologin_acc" ]]; then
                is_nologin_account=true
                break
            fi
        done
        
        if [[ "$is_nologin_account" == "true" ]]; then
            # 로그인 불필요 계정의 쉘 확인
            
            # 부적절한 쉘 (로그인 가능한 쉘)
            if [[ "$shell" == "/bin/bash" ]] || \
               [[ "$shell" == "/bin/sh" ]] || \
               [[ "$shell" == "/bin/ksh" ]] || \
               [[ "$shell" == "/bin/csh" ]] || \
               [[ "$shell" == "/bin/tcsh" ]] || \
               [[ "$shell" == "/usr/bin/bash" ]] || \
               [[ "$shell" == "/usr/bin/ksh" ]] || \
               [[ "$shell" == "/usr/bin/csh" ]]; then
                IMPROPER_SHELL_ACCOUNTS+=("$username($shell)")
            # 적절한 쉘 (로그인 불가능한 쉘)
            elif [[ "$shell" == "/bin/false" ]] || \
                 [[ "$shell" == "/sbin/nologin" ]] || \
                 [[ "$shell" == "/usr/sbin/nologin" ]] || \
                 [[ "$shell" == "/bin/sync" ]] || \
                 [[ -z "$shell" ]]; then
                PROPER_SHELL_ACCOUNTS+=("$username($shell)")
            else
                # 기타 쉘 (확인 필요)
                IMPROPER_SHELL_ACCOUNTS+=("$username($shell)")
            fi
        fi
    done < "$PASSWD_FILE"
    
    # =============================================================================
    # 최종 판정
    # =============================================================================
    
    IMPROPER_COUNT=${#IMPROPER_SHELL_ACCOUNTS[@]}
    PROPER_COUNT=${#PROPER_SHELL_ACCOUNTS[@]}
    TOTAL_NOLOGIN=$((IMPROPER_COUNT + PROPER_COUNT))
    
    if [[ "$IMPROPER_COUNT" -eq 0 ]] && [[ "$TOTAL_NOLOGIN" -gt 0 ]]; then
        STATUS="양호"
        CURRENT_STATE="모든 로그인 불필요 계정에 /bin/false 또는 /sbin/nologin 쉘이 적절히 부여되어 있습니다. (확인된 계정 수: $TOTAL_NOLOGIN개)"
    elif [[ "$IMPROPER_COUNT" -eq 0 ]]; then
        STATUS="양호"
        CURRENT_STATE="로그인이 불필요한 계정의 쉘 설정이 적절합니다."
    elif [[ "$IMPROPER_COUNT" -le 2 ]]; then
        STATUS="취약"
        IMPROPER_LIST=$(IFS=', '; echo "${IMPROPER_SHELL_ACCOUNTS[*]}")
        CURRENT_STATE="$IMPROPER_COUNT개의 로그인 불필요 계정에 부적절한 쉘이 부여되어 있습니다. 해당 계정: $IMPROPER_LIST (쉘을 /bin/false 또는 /sbin/nologin으로 변경 필요)"
    else
        STATUS="취약"
        IMPROPER_LIST=$(IFS=', '; echo "${IMPROPER_SHELL_ACCOUNTS[*]}")
        CURRENT_STATE="$IMPROPER_COUNT개의 로그인 불필요 계정에 부적절한 쉘이 부여되어 있습니다. 이는 비인가자의 시스템 접근 위험을 증가시킵니다. 해당 계정: $IMPROPER_LIST"
    fi
fi

# =============================================================================
# 출력
# =============================================================================

output_json "$CHECK_CODE" "$STATUS" "$(escape_json_string "$CURRENT_STATE")"
