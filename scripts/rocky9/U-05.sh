#!/bin/bash

################################################################################
# KISA 취약점 분석: U-05
# 항목명: root 이외의 UID가 '0' 금지
# 점검 내용: /etc/passwd에서 root 이외의 계정이 UID=0을 가지고 있는지 점검
# 판단 기준:
#   양호: root 계정만 UID=0을 가지는 경우
#   취약: root 이외의 계정이 UID=0을 가지는 경우
# 점검 대상: /etc/passwd
# 위험도: 상
################################################################################

# 스크립트 디렉토리
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/common.sh"

# root 권한 확인
check_root

# 점검 코드
CHECK_CODE="U-05"

# 결과 변수
STATUS=""
CURRENT_STATE=""

# 설정 파일 경로
PASSWD_FILE="/etc/passwd"

# =============================================================================
# 점검 로직
# =============================================================================

if [[ ! -f "$PASSWD_FILE" ]]; then
    STATUS="수동 확인 필요"
    CURRENT_STATE="$PASSWD_FILE 파일을 찾을 수 없습니다."
else
    # /etc/passwd 파일 분석
    # 형식: username:password:uid:gid:gecos:home:shell
    
    DUPLICATE_UID_ZERO=()
    ROOT_ACCOUNT_FOUND=false
    
    while IFS=':' read -r username password uid gid gecos home shell; do
        # 공백 라인 또는 주석 스킵
        [[ -z "$username" ]] && continue
        [[ "$username" =~ ^# ]] && continue
        
        # uid가 0인 경우 확인
        if [[ "$uid" -eq 0 ]]; then
            if [[ "$username" == "root" ]]; then
                # root 계정 (정상)
                ROOT_ACCOUNT_FOUND=true
            else
                # root 이외의 계정이 UID=0을 가짐 (취약)
                DUPLICATE_UID_ZERO+=("$username")
            fi
        fi
    done < "$PASSWD_FILE"
    
    # =============================================================================
    # 최종 판정
    # =============================================================================
    
    if [[ ${#DUPLICATE_UID_ZERO[@]} -eq 0 ]]; then
        STATUS="양호"
        if [[ "$ROOT_ACCOUNT_FOUND" == "true" ]]; then
            CURRENT_STATE="root 계정만 UID=0을 가지고 있으며, root 이외의 계정이 UID=0으로 설정되지 않았습니다."
        else
            CURRENT_STATE="UID=0을 가진 non-root 계정이 없습니다."
        fi
    else
        STATUS="취약"
        DUPLICATE_COUNT=${#DUPLICATE_UID_ZERO[@]}
        DUPLICATE_LIST=$(IFS=', '; echo "${DUPLICATE_UID_ZERO[*]}")
        CURRENT_STATE="root 이외의 $DUPLICATE_COUNT개 계정이 UID=0으로 설정되어 있습니다. 해당 계정: $DUPLICATE_LIST"
    fi
fi

# =============================================================================
# 출력
# =============================================================================

output_json "$CHECK_CODE" "$STATUS" "$(escape_json_string "$CURRENT_STATE")"
