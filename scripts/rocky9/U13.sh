#!/bin/bash

################################################################################
# KISA 취약점 분석: U-13
# 항목명: 안전한 비밀번호 암호화 알고리즘 사용
# 점검 내용: /etc/shadow의 비밀번호 해시 알고리즘 확인
# 판단 기준:
#   양호: SHA-256($5) 또는 SHA-512($6) 알고리즘 사용
#   취약: MD5($1), DES, 또는 기타 취약한 알고리즘 사용
# 점검 대상: /etc/shadow
# 위험도: 상
################################################################################

# 스크립트 디렉토리
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/common.sh"

# root 권한 확인
check_root

# 점검 코드
CHECK_CODE="U-13"

# 결과 변수
STATUS=""
CURRENT_STATE=""

# 설정 파일 경로
SHADOW_FILE="/etc/shadow"

# =============================================================================
# 점검 로직
# =============================================================================

if [[ ! -f "$SHADOW_FILE" ]]; then
    STATUS="수동 확인 필요"
    CURRENT_STATE="$SHADOW_FILE 파일을 찾을 수 없습니다."
else
    
    # 알고리즘별 계정 분류
    declare -a MD5_ACCOUNTS=()          # $1 - MD5 (취약)
    declare -a DES_ACCOUNTS=()          # DES (취약)
    declare -a BLOWFISH_ACCOUNTS=()     # $2a, $2b, $2y - Blowfish/bcrypt
    declare -a SHA256_ACCOUNTS=()       # $5 - SHA-256 (안전)
    declare -a SHA512_ACCOUNTS=()       # $6 - SHA-512 (안전)
    declare -a YESCRYPT_ACCOUNTS=()     # $y - yescrypt (매우 안전)
    declare -a SPECIAL_ACCOUNTS=()      # !, *, 암호 없음 등
    declare -a UNKNOWN_ACCOUNTS=()      # 미식별 알고리즘
    
    # /etc/shadow 파일 분석
    # 형식: username:encrypted_password:...
    while IFS=':' read -r username password rest; do
        # 공백 라인 또는 주석 스킵
        [[ -z "$username" ]] && continue
        [[ "$username" =~ ^# ]] && continue
        
        # root 계정 스킵 (선택사항)
        # [[ "$username" == "root" ]] && continue
        
        # 비밀번호 필드 분석
        if [[ "$password" == "!" ]] || [[ "$password" == "*" ]] || [[ "$password" == "!!" ]] || [[ "$password" == "*!" ]]; then
            # 계정 비활성화
            SPECIAL_ACCOUNTS+=("$username(비활성화)")
        elif [[ -z "$password" ]]; then
            # 비밀번호 없음
            SPECIAL_ACCOUNTS+=("$username(비밀번호 없음)")
        elif [[ "$password" =~ ^\$1\$ ]]; then
            # MD5 (취약)
            MD5_ACCOUNTS+=("$username")
        elif [[ "$password" =~ ^\$2[aby]\$ ]]; then
            # Blowfish/bcrypt
            BLOWFISH_ACCOUNTS+=("$username")
        elif [[ "$password" =~ ^\$5\$ ]]; then
            # SHA-256 (안전)
            SHA256_ACCOUNTS+=("$username")
        elif [[ "$password" =~ ^\$6\$ ]]; then
            # SHA-512 (안전)
            SHA512_ACCOUNTS+=("$username")
        elif [[ "$password" =~ ^\$y\$ ]]; then
            # yescrypt (매우 안전)
            YESCRYPT_ACCOUNTS+=("$username")
        elif [[ "$password" =~ ^[a-zA-Z0-9./]{13}$ ]]; then
            # DES (13자 암호화, 취약)
            DES_ACCOUNTS+=("$username")
        else
            # 미식별 알고리즘
            UNKNOWN_ACCOUNTS+=("$username($password)")
        fi
    done < "$SHADOW_FILE"
    
    # =============================================================================
    # 최종 판정
    # =============================================================================
    
    VULNERABLE_COUNT=$((${#MD5_ACCOUNTS[@]} + ${#DES_ACCOUNTS[@]}))
    WEAK_COUNT=${#BLOWFISH_ACCOUNTS[@]}
    SAFE_COUNT=$((${#SHA256_ACCOUNTS[@]} + ${#SHA512_ACCOUNTS[@]} + ${#YESCRYPT_ACCOUNTS[@]}))
    INACTIVE_COUNT=${#SPECIAL_ACCOUNTS[@]}
    UNKNOWN_COUNT=${#UNKNOWN_ACCOUNTS[@]}
    TOTAL_ACTIVE=$((VULNERABLE_COUNT + WEAK_COUNT + SAFE_COUNT))
    
    if [[ "$VULNERABLE_COUNT" -eq 0 ]] && [[ "$UNKNOWN_COUNT" -eq 0 ]]; then
        STATUS="양호"
        
        if [[ "$SAFE_COUNT" -gt 0 ]]; then
            SHA256_COUNT=${#SHA256_ACCOUNTS[@]}
            SHA512_COUNT=${#SHA512_ACCOUNTS[@]}
            YESCRYPT_COUNT=${#YESCRYPT_ACCOUNTS[@]}
            
            DETAIL=""
            [[ "$SHA256_COUNT" -gt 0 ]] && DETAIL="SHA-256: $SHA256_COUNT개"
            [[ "$SHA512_COUNT" -gt 0 ]] && { [[ -n "$DETAIL" ]] && DETAIL="$DETAIL, "; DETAIL="${DETAIL}SHA-512: $SHA512_COUNT개"; }
            [[ "$YESCRYPT_COUNT" -gt 0 ]] && { [[ -n "$DETAIL" ]] && DETAIL="$DETAIL, "; DETAIL="${DETAIL}yescrypt: $YESCRYPT_COUNT개"; }
            
            CURRENT_STATE="모든 활성 사용자 계정이 안전한 비밀번호 암호화 알고리즘을 사용하고 있습니다. ($DETAIL)"
        else
            CURRENT_STATE="모든 사용자 계정이 안전한 암호화 알고리즘을 사용하거나 비활성화되어 있습니다."
        fi
    elif [[ "$VULNERABLE_COUNT" -gt 0 ]]; then
        STATUS="취약"
        
        VULNERABLE_LIST=""
        if [[ ${#MD5_ACCOUNTS[@]} -gt 0 ]]; then
            MD5_TEXT=$(IFS=', '; echo "${MD5_ACCOUNTS[*]}")
            VULNERABLE_LIST="MD5(\$1) 알고리즘: $MD5_TEXT"
        fi
        
        if [[ ${#DES_ACCOUNTS[@]} -gt 0 ]]; then
            DES_TEXT=$(IFS=', '; echo "${DES_ACCOUNTS[*]}")
            [[ -n "$VULNERABLE_LIST" ]] && VULNERABLE_LIST="$VULNERABLE_LIST; "
            VULNERABLE_LIST="${VULNERABLE_LIST}DES 알고리즘: $DES_TEXT"
        fi
        
        CURRENT_STATE="$VULNERABLE_COUNT개의 계정이 취약한 비밀번호 암호화 알고리즘(MD5, DES)을 사용 중입니다. $VULNERABLE_LIST. 영향받은 계정의 비밀번호를 재설정하여 SHA-256 이상의 안전한 알고리즘을 적용해야 합니다."
    elif [[ "$UNKNOWN_COUNT" -gt 0 ]]; then
        STATUS="수동 확인 필요"
        UNKNOWN_TEXT=$(IFS=', '; echo "${UNKNOWN_ACCOUNTS[*]}")
        CURRENT_STATE="미식별 알고리즘을 사용하는 계정이 발견되었습니다. $UNKNOWN_COUNT개 계정: $UNKNOWN_TEXT. 이들 계정의 암호화 알고리즘을 확인 후 필요시 업그레이드하세요."
    else
        STATUS="양호"
        CURRENT_STATE="모든 활성 사용자가 안전한 비밀번호 암호화 알고리즘을 사용하고 있습니다."
    fi
fi

# =============================================================================
# 출력
# =============================================================================

output_json "$CHECK_CODE" "$STATUS" "$(escape_json_string "$CURRENT_STATE")"
