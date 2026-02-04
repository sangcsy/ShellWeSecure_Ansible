#!/bin/bash

################################################################################
# KISA 취약점 분석: U-12
# 항목명: 세션 종료 시간 설정
# 점검 내용: 사용자 쉘에 대한 환경설정 파일에서 Session Timeout(TMOUT) 설정 여부 점검
# 판단 기준:
#   양호: Session Timeout이 600초(10분) 이하로 설정된 경우
#   취약: Session Timeout이 설정되지 않았거나 600초 초과로 설정된 경우
# 점검 대상: /etc/profile, /etc/bashrc, /etc/zshrc, /etc/kshrc 등
# 위험도: 중
################################################################################

# 스크립트 디렉토리
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/common.sh"

# root 권한 확인
check_root

# 점검 코드
CHECK_CODE="U-12"

# 결과 변수
STATUS=""
CURRENT_STATE=""

# =============================================================================
# 점검 로직
# =============================================================================

# 확인할 쉘 환경설정 파일들
declare -a PROFILE_FILES=(
    "/etc/profile"
    "/etc/bashrc"
    "/etc/bash.bashrc"
    "/etc/zshrc"
    "/etc/kshrc"
    "/etc/cshrc"
)

TMOUT_FOUND=false
TMOUT_VALUE=""
TMOUT_FILES=()

# 1. 시스템 전체 환경설정 파일 검색
for profile_file in "${PROFILE_FILES[@]}"; do
    if [[ -f "$profile_file" ]]; then
        # TMOUT 설정 찾기 (주석 제외)
        # 형식: TMOUT=600, export TMOUT=600, typeset -i TMOUT=600 등
        tmout_line=$(grep -E "^[[:space:]]*(export[[:space:]]+)?TMOUT[[:space:]]*=" "$profile_file" 2>/dev/null | \
                    grep -v "^[[:space:]]*#" | head -1)
        
        if [[ -n "$tmout_line" ]]; then
            TMOUT_FOUND=true
            # TMOUT 값 추출
            extracted_value=$(echo "$tmout_line" | sed 's/.*TMOUT[[:space:]]*=[[:space:]]*\([0-9]*\).*/\1/')
            
            if [[ -z "$TMOUT_VALUE" ]]; then
                TMOUT_VALUE="$extracted_value"
            fi
            
            TMOUT_FILES+=("$profile_file=$extracted_value")
        fi
    fi
done

# 2. 추가 확인: /etc/bashrc.d/ 또는 /etc/bash.bashrc.d/ 디렉토리 확인
if [[ -d "/etc/bashrc.d" ]]; then
    for bashrc_d_file in /etc/bashrc.d/*.sh 2>/dev/null; do
        if [[ -f "$bashrc_d_file" ]]; then
            tmout_line=$(grep -E "^[[:space:]]*(export[[:space:]]+)?TMOUT[[:space:]]*=" "$bashrc_d_file" 2>/dev/null | \
                        grep -v "^[[:space:]]*#" | head -1)
            
            if [[ -n "$tmout_line" ]]; then
                TMOUT_FOUND=true
                extracted_value=$(echo "$tmout_line" | sed 's/.*TMOUT[[:space:]]*=[[:space:]]*\([0-9]*\).*/\1/')
                
                if [[ -z "$TMOUT_VALUE" ]]; then
                    TMOUT_VALUE="$extracted_value"
                fi
                
                TMOUT_FILES+=("$bashrc_d_file=$extracted_value")
            fi
        fi
    done
fi

# 3. SSH 접속 시 TMOUT 설정 확인 (/etc/ssh/sshd_config)
SSH_IDLE_TIMEOUT=""
if [[ -f "/etc/ssh/sshd_config" ]]; then
    # ClientAliveInterval 확인 (초 단위)
    client_alive=$(grep -E "^[[:space:]]*ClientAliveInterval" /etc/ssh/sshd_config 2>/dev/null | \
                  grep -v "^[[:space:]]*#" | awk '{print $2}' | head -1)
    
    if [[ -n "$client_alive" ]]; then
        SSH_IDLE_TIMEOUT="$client_alive"
        if [[ -z "$TMOUT_VALUE" ]]; then
            TMOUT_VALUE="$client_alive"
        fi
    fi
fi

# =============================================================================
# 최종 판정
# =============================================================================

if [[ "$TMOUT_FOUND" == "true" ]]; then
    # TMOUT 설정이 있으면 값 검증
    if [[ -n "$TMOUT_VALUE" ]] && [[ "$TMOUT_VALUE" -le 600 ]]; then
        STATUS="양호"
        MINUTES=$((TMOUT_VALUE / 60))
        SECONDS=$((TMOUT_VALUE % 60))
        
        TIMEOUT_DESC=""
        if [[ "$MINUTES" -gt 0 ]]; then
            TIMEOUT_DESC="${MINUTES}분"
        fi
        if [[ "$SECONDS" -gt 0 ]]; then
            [[ -n "$TIMEOUT_DESC" ]] && TIMEOUT_DESC="$TIMEOUT_DESC "
            TIMEOUT_DESC="${TIMEOUT_DESC}${SECONDS}초"
        fi
        
        FILES_TEXT=$(IFS=', '; echo "${TMOUT_FILES[*]}")
        CURRENT_STATE="세션 타임아웃이 적절히 설정되어 있습니다. (TMOUT=$TMOUT_VALUE초 = $TIMEOUT_DESC, 설정 파일: $FILES_TEXT)"
    elif [[ -n "$TMOUT_VALUE" ]]; then
        STATUS="취약"
        CURRENT_STATE="세션 타임아웃 값($TMOUT_VALUE초)이 권장 기준(600초 이하)을 초과합니다. (설정 파일: ${TMOUT_FILES[*]})"
    else
        STATUS="취약"
        CURRENT_STATE="세션 타임아웃이 설정되어 있으나 값이 명확하지 않습니다."
    fi
elif [[ -n "$SSH_IDLE_TIMEOUT" ]]; then
    # SSH 레벨에서만 타임아웃 설정된 경우
    if [[ "$SSH_IDLE_TIMEOUT" -le 600 ]]; then
        STATUS="양호"
        MINUTES=$((SSH_IDLE_TIMEOUT / 60))
        CURRENT_STATE="SSH ClientAliveInterval로 세션 타임아웃이 설정되어 있습니다. (값: ${SSH_IDLE_TIMEOUT}초 = ${MINUTES}분)"
    else
        STATUS="취약"
        CURRENT_STATE="SSH ClientAliveInterval 값(${SSH_IDLE_TIMEOUT}초)이 권장 기준을 초과합니다."
    fi
else
    STATUS="취약"
    CURRENT_STATE="세션 타임아웃(TMOUT)이 설정되지 않았습니다. 유휴 세션이 자동으로 종료되지 않을 수 있습니다. /etc/profile 또는 /etc/bashrc에 TMOUT=600을 추가하여 10분 이상 비활성 세션을 자동 종료하도록 설정해야 합니다."
fi

# =============================================================================
# 출력
# =============================================================================

output_json "$CHECK_CODE" "$STATUS" "$(escape_json_string "$CURRENT_STATE")"
