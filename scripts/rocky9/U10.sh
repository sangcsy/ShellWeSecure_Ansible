#!/bin/bash

################################################################################
# KISA 취약점 분석: U-10
# 항목명: 동일한 UID 금지
# 점검 내용: /etc/passwd 파일 내 UID가 동일한 사용자 계정 존재 여부 점검
# 판단 기준:
#   양호: 동일한 UID로 설정된 사용자 계정이 존재하지 않는 경우
#   취약: 동일한 UID로 설정된 사용자 계정이 존재하는 경우
# 점검 대상: /etc/passwd
# 위험도: 상
################################################################################

# 스크립트 디렉토리
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/common.sh"

# root 권한 확인
check_root

# 점검 코드
CHECK_CODE="U-10"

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
    
    # UID별 계정 목록 저장
    declare -A UID_ACCOUNTS=()    # UID => 계정명 (콤마 구분)
    declare -a DUPLICATE_UIDS=()  # 중복된 UID 목록
    
    # /etc/passwd 파일 분석
    # 형식: username:password:uid:gid:gecos:home:shell
    while IFS=':' read -r username password uid gid gecos home shell; do
        # 공백 라인 또는 주석 스킵
        [[ -z "$username" ]] && continue
        [[ "$username" =~ ^# ]] && continue
        
        # UID별 계정 목록에 추가
        if [[ -z "${UID_ACCOUNTS[$uid]}" ]]; then
            UID_ACCOUNTS[$uid]="$username"
        else
            # 이미 존재하는 UID - 중복 발견
            UID_ACCOUNTS[$uid]="${UID_ACCOUNTS[$uid]},$username"
        fi
    done < "$PASSWD_FILE"
    
    # 중복된 UID 찾기
    for uid in "${!UID_ACCOUNTS[@]}"; do
        accounts="${UID_ACCOUNTS[$uid]}"
        account_count=$(echo "$accounts" | tr ',' '\n' | wc -l)
        
        if [[ "$account_count" -gt 1 ]]; then
            DUPLICATE_UIDS+=("UID=$uid: $accounts")
        fi
    done
    
    # =============================================================================
    # 최종 판정
    # =============================================================================
    
    TOTAL_UIDS=${#UID_ACCOUNTS[@]}
    DUPLICATE_COUNT=${#DUPLICATE_UIDS[@]}
    
    if [[ "$DUPLICATE_COUNT" -eq 0 ]]; then
        STATUS="양호"
        CURRENT_STATE="모든 사용자 계정이 고유한 UID를 가지고 있습니다. (총 UID 수: $TOTAL_UIDS개, 중복 없음)"
    else
        STATUS="취약"
        DUPLICATE_LIST=$(IFS='; '; echo "${DUPLICATE_UIDS[*]}")
        CURRENT_STATE="$DUPLICATE_COUNT개의 중복된 UID가 발견되었습니다. 동일한 UID를 가진 계정 목록: $DUPLICATE_LIST"
    fi
fi

# =============================================================================
# 출력
# =============================================================================

output_json "$CHECK_CODE" "$STATUS" "$(escape_json_string "$CURRENT_STATE")"
