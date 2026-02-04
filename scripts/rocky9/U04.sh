#!/bin/bash

################################################################################
# KISA 취약점 분석: U-04
# 항목명: 비밀번호 파일 보호
# 점검 내용: /etc/passwd의 비밀번호가 암호화 저장(shadow) 또는 암호화 여부 점검
# 판단 기준:
#   양호: 쉐도우 비밀번호 사용 (passwd의 2번째 필드가 'x' 또는 '*')
#        또는 비밀번호 암호화되어 저장
#   취약: 쉐도우 미사용, 평문 비밀번호 저장
# 점검 대상: /etc/passwd, /etc/shadow
# 위험도: 상
################################################################################

# 스크립트 디렉토리
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/common.sh"

# root 권한 확인
check_root

# 점검 코드
CHECK_CODE="U-04"

# 결과 변수
STATUS=""
CURRENT_STATE=""

# 설정 파일 경로
PASSWD_FILE="/etc/passwd"
SHADOW_FILE="/etc/shadow"

# =============================================================================
# 점검 로직
# =============================================================================

if [[ ! -f "$PASSWD_FILE" ]]; then
    STATUS="수동 확인 필요"
    CURRENT_STATE="$PASSWD_FILE 파일을 찾을 수 없습니다."
else
    SHADOW_USED=false
    PLAINTEXT_FOUND=false
    INVALID_USERS=()
    SYSTEM_USERS=()
    
    # /etc/passwd 파일 분석
    # 형식: username:password:uid:gid:gecos:home:shell
    while IFS=':' read -r username password uid gid rest; do
        # 공백 라인 또는 주석 스킵
        [[ -z "$username" ]] && continue
        [[ "$username" =~ ^# ]] && continue
        
        # 시스템 계정 (uid < 1000) 제외 분석
        if [[ "$uid" -lt 1000 ]]; then
            SYSTEM_USERS+=("$username")
            continue
        fi
        
        # 비밀번호 필드 검사
        if [[ "$password" == "x" ]] || [[ "$password" == "X" ]]; then
            # Shadow 사용 (양호)
            SHADOW_USED=true
        elif [[ "$password" == "*" ]] || [[ "$password" == "!" ]] || [[ "$password" == "!!" ]]; then
            # 계정 비활성화 (양호)
            continue
        elif [[ -z "$password" ]]; then
            # 비밀번호 없음 (취약 - 로그인 가능한 계정)
            INVALID_USERS+=("$username(비밀번호 없음)")
            PLAINTEXT_FOUND=true
        else
            # 평문 또는 암호화된 문자가 /etc/passwd에 직접 저장됨 (취약)
            INVALID_USERS+=("$username(비밀번호 직접 저장)")
            PLAINTEXT_FOUND=true
        fi
    done < "$PASSWD_FILE"
    
    # /etc/shadow 파일 존재 확인
    SHADOW_FILE_EXISTS=false
    SHADOW_READABLE=false
    
    if [[ -f "$SHADOW_FILE" ]]; then
        SHADOW_FILE_EXISTS=true
        
        # shadow 파일 권한 확인
        SHADOW_PERM=$(stat -c '%a' "$SHADOW_FILE" 2>/dev/null)
        if [[ "$SHADOW_PERM" == "640" ]] || [[ "$SHADOW_PERM" == "000" ]]; then
            SHADOW_READABLE=true
        fi
    fi
    
    # /etc/passwd 파일 권한 확인
    PASSWD_PERM=$(stat -c '%a' "$PASSWD_FILE" 2>/dev/null)
    PASSWD_PERM_OK=false
    if [[ "$PASSWD_PERM" == "644" ]]; then
        PASSWD_PERM_OK=true
    fi
fi

# =============================================================================
# 최종 판정
# =============================================================================

if [[ "$SHADOW_USED" == "true" ]] && [[ "$SHADOW_FILE_EXISTS" == "true" ]] && [[ "$PLAINTEXT_FOUND" == "false" ]]; then
    STATUS="양호"
    DETAIL="Shadow 비밀번호 정책이 적용되어 있으며,"
    DETAIL="$DETAIL 모든 활성 사용자 계정의 비밀번호가 /etc/shadow에 암호화되어 저장되고 있습니다."
    
    if [[ "$SHADOW_READABLE" == "true" ]]; then
        DETAIL="$DETAIL (shadow 파일 권한: ${SHADOW_PERM})"
    fi
    
    CURRENT_STATE="$DETAIL"
elif [[ "$SHADOW_FILE_EXISTS" == "false" ]] && [[ "$PLAINTEXT_FOUND" == "true" ]]; then
    STATUS="취약"
    INVALID_COUNT=${#INVALID_USERS[@]}
    INVALID_LIST=$(IFS=', '; echo "${INVALID_USERS[*]}")
    CURRENT_STATE="비밀번호가 /etc/passwd에 직접 저장되어 있습니다. 영향받는 계정: ${INVALID_LIST} (/etc/shadow 파일 미존재)"
elif [[ "$PLAINTEXT_FOUND" == "true" ]]; then
    STATUS="취약"
    INVALID_COUNT=${#INVALID_USERS[@]}
    INVALID_LIST=$(IFS=', '; echo "${INVALID_USERS[*]}")
    CURRENT_STATE="일부 사용자 계정의 비밀번호가 /etc/passwd에 직접 저장되어 있습니다. 영향받는 계정: ${INVALID_LIST}"
elif [[ "$SHADOW_FILE_EXISTS" == "false" ]]; then
    STATUS="취약"
    CURRENT_STATE="/etc/shadow 파일이 존재하지 않습니다. Shadow 비밀번호 정책(pwconv)을 적용하여 비밀번호를 /etc/shadow로 이동해야 합니다."
elif [[ "$SHADOW_READABLE" == "false" ]]; then
    STATUS="취약"
    CURRENT_STATE="/etc/shadow 파일이 존재하나 권한(${SHADOW_PERM})이 부적절합니다. 권한을 640 또는 600으로 설정해야 합니다."
else
    STATUS="양호"
    DETAIL="비밀번호 파일 보호가 적절히 설정되어 있습니다."
    DETAIL="$DETAIL (passwd 권한: ${PASSWD_PERM}, shadow 권한: ${SHADOW_PERM})"
    CURRENT_STATE="$DETAIL"
fi

# =============================================================================
# 출력
# =============================================================================

output_json "$CHECK_CODE" "$STATUS" "$(escape_json_string "$CURRENT_STATE")"
