#!/bin/bash

################################################################################
# KISA 취약점 분석: U-03
# 항목명: 계정 잠금 임계값 설정
# 점검 내용: 로그인 실패 시 계정 잠금 임계값 설정 여부
# 판단 기준:
#   양호: 계정 잠금 임계값이 10회 이하로 설정된 경우
#   취약: 설정되지 않았거나 10회 초과로 설정된 경우
# 점검 대상: /etc/pam.d/system-auth (Rocky), /etc/pam.d/common-auth (Ubuntu)
# 위험도: 상
################################################################################

# 스크립트 디렉토리
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/common.sh"

# root 권한 확인
check_root

# 점검 코드
CHECK_CODE="U-03"

# 결과 변수
STATUS=""
CURRENT_STATE=""

# OS 타입 판단
OS_TYPE=$(get_os_type)

# PAM 설정 파일 경로 결정
if [[ "$OS_TYPE" == "rocky" ]]; then
    PAM_FILE="/etc/pam.d/system-auth"
    PAM_FILE_COMMON="/etc/pam.d/system-auth-ac"  # system-auth-ac도 확인
elif [[ "$OS_TYPE" == "ubuntu" ]]; then
    PAM_FILE="/etc/pam.d/common-auth"
    PAM_FILE_COMMON=""
else
    PAM_FILE="/etc/pam.d/system-auth"
    PAM_FILE_COMMON="/etc/pam.d/common-auth"
fi

# =============================================================================
# 점검 로직
# =============================================================================

FAILLOCK_CONFIGURED=false
FAILLOCK_DENY_VALUE=""
FAILLOCK_UNLOCK_TIME=""
TALLY2_CONFIGURED=false
TALLY2_DENY_VALUE=""

# 1. PAM 파일 확인
if [[ ! -f "$PAM_FILE" ]]; then
    STATUS="수동 확인 필요"
    CURRENT_STATE="PAM 설정 파일($PAM_FILE)을 찾을 수 없습니다."
else
    # 2. pam_faillock 모듈 확인 (최신 방식)
    if grep -q "pam_faillock\|pam_tally" "$PAM_FILE" 2>/dev/null; then
        
        # pam_faillock 확인
        if grep -q "pam_faillock" "$PAM_FILE" 2>/dev/null; then
            FAILLOCK_CONFIGURED=true
            
            # deny 값 추출 (로그인 실패 횟수)
            FAILLOCK_DENY_VALUE=$(grep "pam_faillock" "$PAM_FILE" 2>/dev/null | \
                                 grep -o "deny=[0-9]*" | head -1 | awk -F= '{print $2}')
            
            # unlock_time 값 추출 (잠금 해제 시간, 초 단위)
            FAILLOCK_UNLOCK_TIME=$(grep "pam_faillock" "$PAM_FILE" 2>/dev/null | \
                                  grep -o "unlock_time=[0-9]*" | head -1 | awk -F= '{print $2}')
        fi
        
        # pam_tally2 확인 (legacy)
        if grep -q "pam_tally2" "$PAM_FILE" 2>/dev/null; then
            TALLY2_CONFIGURED=true
            
            # deny 값 추출
            TALLY2_DENY_VALUE=$(grep "pam_tally2" "$PAM_FILE" 2>/dev/null | \
                               grep -o "deny=[0-9]*" | head -1 | awk -F= '{print $2}')
        fi
    fi
    
    # PAM 파일이 여러 개인 경우 추가 확인
    if [[ -n "$PAM_FILE_COMMON" ]] && [[ -f "$PAM_FILE_COMMON" ]]; then
        if [[ "$FAILLOCK_CONFIGURED" == "false" ]] && grep -q "pam_faillock" "$PAM_FILE_COMMON" 2>/dev/null; then
            FAILLOCK_CONFIGURED=true
            FAILLOCK_DENY_VALUE=$(grep "pam_faillock" "$PAM_FILE_COMMON" 2>/dev/null | \
                                 grep -o "deny=[0-9]*" | head -1 | awk -F= '{print $2}')
            FAILLOCK_UNLOCK_TIME=$(grep "pam_faillock" "$PAM_FILE_COMMON" 2>/dev/null | \
                                  grep -o "unlock_time=[0-9]*" | head -1 | awk -F= '{print $2}')
        fi
    fi
fi

# =============================================================================
# 최종 판정
# =============================================================================

if [[ "$FAILLOCK_CONFIGURED" == "true" ]]; then
    # pam_faillock 설정 확인
    if [[ -z "$FAILLOCK_DENY_VALUE" ]]; then
        STATUS="취약"
        CURRENT_STATE="pam_faillock 모듈이 설정되어 있으나 deny 값(로그인 실패 횟수)이 명확하지 않습니다. 계정 잠금 임계값이 명시적으로 설정되지 않았을 가능성이 있습니다."
    elif [[ "$FAILLOCK_DENY_VALUE" -le 10 ]]; then
        STATUS="양호"
        UNLOCK_TIME_TEXT=""
        if [[ -n "$FAILLOCK_UNLOCK_TIME" ]]; then
            UNLOCK_SECONDS=$((FAILLOCK_UNLOCK_TIME % 60))
            UNLOCK_MINUTES=$(((FAILLOCK_UNLOCK_TIME / 60) % 60))
            UNLOCK_HOURS=$((FAILLOCK_UNLOCK_TIME / 3600))
            if [[ "$UNLOCK_HOURS" -gt 0 ]]; then
                UNLOCK_TIME_TEXT="(자동 해제: ${UNLOCK_HOURS}시간 ${UNLOCK_MINUTES}분)"
            else
                UNLOCK_TIME_TEXT="(자동 해제: ${UNLOCK_MINUTES}분)"
            fi
        fi
        CURRENT_STATE="계정 잠금 임계값이 적절히 설정되어 있습니다. 로그인 실패 ${FAILLOCK_DENY_VALUE}회 이후 계정 잠금 $UNLOCK_TIME_TEXT"
    else
        STATUS="취약"
        CURRENT_STATE="계정 잠금 임계값(${FAILLOCK_DENY_VALUE}회)이 10회 초과로 설정되어 있습니다. 무차별 대입 공격에 충분한 보호가 되지 않습니다."
    fi
elif [[ "$TALLY2_CONFIGURED" == "true" ]]; then
    # pam_tally2 설정 확인 (legacy)
    if [[ -z "$TALLY2_DENY_VALUE" ]]; then
        STATUS="취약"
        CURRENT_STATE="pam_tally2 모듈이 설정되어 있으나 deny 값이 명확하지 않습니다. 계정 잠금 임계값이 불명확합니다."
    elif [[ "$TALLY2_DENY_VALUE" -le 10 ]]; then
        STATUS="양호"
        CURRENT_STATE="계정 잠금 임계값(pam_tally2)이 적절히 설정되어 있습니다. 로그인 실패 ${TALLY2_DENY_VALUE}회 이후 계정 잠금"
    else
        STATUS="취약"
        CURRENT_STATE="계정 잠금 임계값(${TALLY2_DENY_VALUE}회)이 10회 초과로 설정되어 있습니다. 무차별 대입 공격 방어가 불충분합니다."
    fi
else
    STATUS="취약"
    CURRENT_STATE="계정 잠금 임계값이 설정되어 있지 않습니다. pam_faillock 또는 pam_tally2 모듈을 통한 계정 잠금 정책을 구성해야 합니다."
fi

# =============================================================================
# 출력
# =============================================================================

output_json "$CHECK_CODE" "$STATUS" "$(escape_json_string "$CURRENT_STATE")"
