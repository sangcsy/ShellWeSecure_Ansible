#!/bin/bash

################################################################################
# KISA 취약점 분석: U-02
# 항목명: 비밀번호 관리정책 설정
# 점검 내용: 비밀번호 복잡성, 변경 주기, 최소 사용 기간 등 설정 확인
# 판단 기준:
#   양호: 비밀번호 관리 정책이 적절히 설정된 경우
#       - 최대 사용 기간: 90일 이하
#       - 최소 사용 기간: 1일 이상
#       - 경고 기간: 설정됨
#       - 최소 길이: 8자 이상
#       - 복잡성: 영문, 숫자, 특수문자 포함
#   취약: 비밀번호 관리 정책이 불충분하거나 설정되지 않은 경우
# 위험도: 상
################################################################################

# 스크립트 디렉토리
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/common.sh"

# root 권한 확인
check_root

# 점검 코드
CHECK_CODE="U-02"

# 결과 변수
STATUS=""
CURRENT_STATE=""

# 설정 파일 경로
LOGIN_DEFS="/etc/login.defs"
PWQUALITY_CONF="/etc/security/pwquality.conf"
PAM_SYSTEM_AUTH="/etc/pam.d/system-auth"
PAM_COMMON_PWD="/etc/pam.d/common-password"

# =============================================================================
# 점검 로직
# =============================================================================

# 1. login.defs에서 비밀번호 정책 추출
declare -A POLICY_STATUS=()
POLICY_ISSUES=()

if [[ ! -f "$LOGIN_DEFS" ]]; then
    STATUS="취약"
    CURRENT_STATE="$LOGIN_DEFS 파일을 찾을 수 없습니다. 비밀번호 정책 설정을 확인할 수 없습니다."
else
    # PASS_MAX_DAYS: 최대 사용 기간 (90일 이하 권장)
    PASS_MAX_DAYS=$(grep -E "^[[:space:]]*PASS_MAX_DAYS" "$LOGIN_DEFS" 2>/dev/null | \
                   grep -v "^[[:space:]]*#" | awk '{print $2}' | tail -1)
    if [[ -z "$PASS_MAX_DAYS" ]]; then
        PASS_MAX_DAYS="미설정"
        POLICY_ISSUES+=("최대 사용 기간 미설정")
    elif [[ "$PASS_MAX_DAYS" -gt 90 ]]; then
        POLICY_ISSUES+=("최대 사용 기간 초과(${PASS_MAX_DAYS}일 > 90일)")
    fi
    
    # PASS_MIN_DAYS: 최소 사용 기간 (1일 이상 권장)
    PASS_MIN_DAYS=$(grep -E "^[[:space:]]*PASS_MIN_DAYS" "$LOGIN_DEFS" 2>/dev/null | \
                   grep -v "^[[:space:]]*#" | awk '{print $2}' | tail -1)
    if [[ -z "$PASS_MIN_DAYS" ]]; then
        PASS_MIN_DAYS="미설정"
        POLICY_ISSUES+=("최소 사용 기간 미설정")
    elif [[ "$PASS_MIN_DAYS" -lt 1 ]]; then
        POLICY_ISSUES+=("최소 사용 기간 부족(${PASS_MIN_DAYS}일 < 1일)")
    fi
    
    # PASS_WARN_AGE: 변경 경고 기간 (7일 이상 권장)
    PASS_WARN_AGE=$(grep -E "^[[:space:]]*PASS_WARN_AGE" "$LOGIN_DEFS" 2>/dev/null | \
                   grep -v "^[[:space:]]*#" | awk '{print $2}' | tail -1)
    if [[ -z "$PASS_WARN_AGE" ]]; then
        PASS_WARN_AGE="미설정"
        POLICY_ISSUES+=("비밀번호 변경 경고 기간 미설정")
    elif [[ "$PASS_WARN_AGE" -lt 7 ]]; then
        POLICY_ISSUES+=("경고 기간 부족(${PASS_WARN_AGE}일 < 7일)")
    fi
    
    # 2. pwquality.conf에서 복잡성 정책 추출
    COMPLEXITY_ISSUES=()
    MINLEN=0
    DCREDIT=0  # 숫자 개수 요구
    UCREDIT=0  # 대문자 개수 요구
    LCREDIT=0  # 소문자 개수 요구
    OCREDIT=0  # 특수문자 개수 요구
    
    if [[ -f "$PWQUALITY_CONF" ]]; then
        MINLEN=$(grep -E "^[[:space:]]*minlen" "$PWQUALITY_CONF" 2>/dev/null | \
                grep -v "^[[:space:]]*#" | awk -F= '{print $NF}' | tail -1)
        MINLEN=${MINLEN:-0}
        
        DCREDIT=$(grep -E "^[[:space:]]*dcredit" "$PWQUALITY_CONF" 2>/dev/null | \
                 grep -v "^[[:space:]]*#" | awk -F= '{print $NF}' | tail -1)
        DCREDIT=${DCREDIT:-0}
        
        UCREDIT=$(grep -E "^[[:space:]]*ucredit" "$PWQUALITY_CONF" 2>/dev/null | \
                 grep -v "^[[:space:]]*#" | awk -F= '{print $NF}' | tail -1)
        UCREDIT=${UCREDIT:-0}
        
        LCREDIT=$(grep -E "^[[:space:]]*lcredit" "$PWQUALITY_CONF" 2>/dev/null | \
                 grep -v "^[[:space:]]*#" | awk -F= '{print $NF}' | tail -1)
        LCREDIT=${LCREDIT:-0}
        
        OCREDIT=$(grep -E "^[[:space:]]*ocredit" "$PWQUALITY_CONF" 2>/dev/null | \
                 grep -v "^[[:space:]]*#" | awk -F= '{print $NF}' | tail -1)
        OCREDIT=${OCREDIT:-0}
    fi
    
    # 복잡성 검사
    if [[ "$MINLEN" -lt 8 ]]; then
        COMPLEXITY_ISSUES+=("최소 길이: ${MINLEN}자 (권장: 8자 이상)")
    fi
    
    if [[ "$DCREDIT" -lt 1 ]]; then
        COMPLEXITY_ISSUES+=("숫자 요구: ${DCREDIT}자 (권장: 1자 이상)")
    fi
    
    if [[ "$UCREDIT" -lt 1 ]]; then
        COMPLEXITY_ISSUES+=("대문자 요구: ${UCREDIT}자 (권장: 1자 이상)")
    fi
    
    if [[ "$LCREDIT" -lt 1 ]]; then
        COMPLEXITY_ISSUES+=("소문자 요구: ${LCREDIT}자 (권장: 1자 이상)")
    fi
    
    if [[ "$OCREDIT" -lt 1 ]]; then
        COMPLEXITY_ISSUES+=("특수문자 요구: ${OCREDIT}자 (권장: 1자 이상)")
    fi
    
    # 3. PAM 모듈 확인 (pwquality 또는 cracklib)
    PAM_MODULE_FOUND=false
    PAM_MODULE_NAME=""
    
    if [[ -f "$PAM_SYSTEM_AUTH" ]]; then
        if grep -q "pam_pwquality\|pam_cracklib" "$PAM_SYSTEM_AUTH" 2>/dev/null; then
            PAM_MODULE_FOUND=true
            if grep -q "pam_pwquality" "$PAM_SYSTEM_AUTH" 2>/dev/null; then
                PAM_MODULE_NAME="pam_pwquality"
            else
                PAM_MODULE_NAME="pam_cracklib"
            fi
        fi
    elif [[ -f "$PAM_COMMON_PWD" ]]; then
        if grep -q "pam_pwquality\|pam_cracklib\|pam_permit" "$PAM_COMMON_PWD" 2>/dev/null; then
            PAM_MODULE_FOUND=true
            if grep -q "pam_pwquality" "$PAM_COMMON_PWD" 2>/dev/null; then
                PAM_MODULE_NAME="pam_pwquality"
            else
                PAM_MODULE_NAME="pam_cracklib"
            fi
        fi
    fi
    
    if [[ "$PAM_MODULE_FOUND" == "false" ]]; then
        COMPLEXITY_ISSUES+=("PAM 모듈(pam_pwquality/pam_cracklib) 미설정")
    fi
fi

# =============================================================================
# 최종 판정
# =============================================================================

# 최대 사용 기간, 최소 사용 기간, 경고 기간, 복잡성 모두 충족
ISSUES_COUNT=$((${#POLICY_ISSUES[@]} + ${#COMPLEXITY_ISSUES[@]}))

if [[ "$ISSUES_COUNT" -eq 0 ]]; then
    STATUS="양호"
    DETAIL="login.defs: 최대=${PASS_MAX_DAYS}일, 최소=${PASS_MIN_DAYS}일, 경고=${PASS_WARN_AGE}일"
    DETAIL="$DETAIL | pwquality: 길이=${MINLEN}자, 숫자=${DCREDIT}개, 대문자=${UCREDIT}개, 소문자=${LCREDIT}개, 특수문자=${OCREDIT}개"
    DETAIL="$DETAIL | PAM: ${PAM_MODULE_NAME}로 강제됨"
    CURRENT_STATE="비밀번호 관리 정책이 적절히 설정되어 있습니다. $DETAIL"
elif [[ "$ISSUES_COUNT" -ge 3 ]]; then
    STATUS="취약"
    ALL_ISSUES=("${POLICY_ISSUES[@]}" "${COMPLEXITY_ISSUES[@]}")
    ISSUES_TEXT=$(IFS=', '; echo "${ALL_ISSUES[*]}")
    CURRENT_STATE="비밀번호 관리 정책이 불충분합니다. 문제점: $ISSUES_TEXT"
else
    STATUS="취약"
    ALL_ISSUES=("${POLICY_ISSUES[@]}" "${COMPLEXITY_ISSUES[@]}")
    ISSUES_TEXT=$(IFS=', '; echo "${ALL_ISSUES[*]}")
    CURRENT_STATE="비밀번호 관리 정책에 부족한 항목이 있습니다. $ISSUES_TEXT"
fi

# =============================================================================
# 출력
# =============================================================================

output_json "$CHECK_CODE" "$STATUS" "$(escape_json_string "$CURRENT_STATE")"
