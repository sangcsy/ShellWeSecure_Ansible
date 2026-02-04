#!/bin/bash

################################################################################
# KISA 취약점 분석: U-01
# 항목명: root 계정 원격 접속 제한
# 점검 내용: /etc/ssh/sshd_config에서 PermitRootLogin 설정 확인
# 판단 기준:
#   양호: PermitRootLogin이 no로 설정되어 있거나 sshd 비활성화
#   취약: PermitRootLogin이 yes 또는 허용되는 다른 값(prohibit-password 등)
# 위험도: 상
################################################################################

# 스크립트 디렉토리
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/common.sh"

# root 권한 확인
check_root

# 점검 코드
CHECK_CODE="U-01"

# SSH 설정 파일 경로
SSHD_CONFIG="/etc/ssh/sshd_config"

# 결과 변수
STATUS=""
CURRENT_STATE=""

# =============================================================================
# 점검 로직
# =============================================================================

# 1. SSH 설정 파일 존재 여부 확인
if [[ ! -f "$SSHD_CONFIG" ]]; then
    STATUS="수동 확인 필요"
    CURRENT_STATE="SSH 설정 파일($SSHD_CONFIG)을 찾을 수 없습니다. SSH 서비스가 설치되지 않았을 수 있습니다."
else
    # 2. PermitRootLogin 값 추출
    # sshd_config 파일에서 주석 제외하고 첫 번째 PermitRootLogin 설정값 추출
    PERMIT_ROOT_LOGIN=$(grep -E "^[[:space:]]*PermitRootLogin" "$SSHD_CONFIG" 2>/dev/null | \
                       grep -v "^[[:space:]]*#" | \
                       head -1 | \
                       awk '{print $2}')
    
    # 3. 설정값에 따른 평가
    if [[ -z "$PERMIT_ROOT_LOGIN" ]]; then
        # 설정이 없으면 OpenSSH 기본값 "yes"가 적용됨 (구버전)
        # 최신 OpenSSH는 기본값이 no이나, 명시적 설정을 권고
        STATUS="취약"
        CURRENT_STATE="PermitRootLogin이 설정되지 않아 기본값이 적용됩니다. SSH 서비스에서 root 원격 로그인이 허용될 수 있습니다."
    else
        # 소문자로 변환하여 비교 (yes, no, without-password 등 다양한 형식 고려)
        PERMIT_ROOT_LOGIN_LOWER=$(echo "$PERMIT_ROOT_LOGIN" | tr '[:upper:]' '[:lower:]')
        
        case "$PERMIT_ROOT_LOGIN_LOWER" in
            "no")
                STATUS="양호"
                CURRENT_STATE="root 계정의 원격 접속이 완전히 차단되어 있습니다. (PermitRootLogin = no)"
                ;;
            "yes")
                STATUS="취약"
                CURRENT_STATE="root 계정의 원격 로그인이 허용되어 있어 무차별 대입 공격 등의 위험에 노출되어 있습니다. (PermitRootLogin = yes)"
                ;;
            "without-password"|"prohibit-password")
                STATUS="취약"
                CURRENT_STATE="root 계정의 공개키 기반 로그인만 허용되고 있습니다. 공개키 탈취 시 접근 위험이 있습니다. (PermitRootLogin = $PERMIT_ROOT_LOGIN_LOWER)"
                ;;
            "forced-commands-only")
                STATUS="취약"
                CURRENT_STATE="root 계정으로의 명령어 제한 로그인만 허용되고 있습니다. 충분한 보안 조치가 아닙니다. (PermitRootLogin = $PERMIT_ROOT_LOGIN_LOWER)"
                ;;
            *)
                STATUS="취약"
                CURRENT_STATE="root 계정의 원격 로그인이 허용되는 설정으로 구성되어 있습니다. (PermitRootLogin = $PERMIT_ROOT_LOGIN_LOWER)"
                ;;
        esac
    fi
fi

# =============================================================================
# 출력
# =============================================================================

output_json "$CHECK_CODE" "$STATUS" "$(escape_json_string "$CURRENT_STATE")"
