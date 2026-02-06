#!/bin/bash

################################################################################
# KISA 취약점 분석: U-06
# 항목명: 사용자 계정 su 기능 제한
# 점검 내용: su 명령어 사용을 제한된 그룹(wheel/sudo)에만 허용하는지 점검
# 판단 기준:
#   양호: su 명령어를 특정 그룹에만 허용 (wheel 또는 sudo)
#        또는 root 계정만 사용하는 경우
#   취약: su 명령어를 모든 사용자가 사용할 수 있도록 설정
# 점검 대상: /etc/pam.d/su, /bin/su 권한, /etc/group
# 위험도: 상
################################################################################

# 스크립트 디렉토리
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/common.sh"

# root 권한 확인
check_root

# 점검 코드
CHECK_CODE="U-06"

# 결과 변수
STATUS=""
CURRENT_STATE=""

# OS 타입 판단
OS_TYPE=$(get_os_type)

# 파일 경로
PAM_SU="/etc/pam.d/su"
PAM_SU_L="/etc/pam.d/su-l"
SU_BINARY="/bin/su"
GROUP_FILE="/etc/group"

# =============================================================================
# 점검 로직
# =============================================================================

SU_GROUP_RESTRICTED=false
PAM_WHEEL_CONFIGURED=false
SU_BINARY_PERM=""
ALLOWED_GROUP=""
ISSUES=()

# 1. su 명령어 이진 파일 권한 확인
if [[ ! -f "$SU_BINARY" ]]; then
    STATUS="수동 확인 필요"
    CURRENT_STATE="su 명령어($SU_BINARY)를 찾을 수 없습니다."
else
    # su 명령어의 setuid 비트 확인
    SU_BINARY_PERM=$(stat -c '%a' "$SU_BINARY" 2>/dev/null)
    SU_BINARY_OWNER=$(stat -c '%U' "$SU_BINARY" 2>/dev/null)
    
    # 첫 자리가 4이면 setuid 비트 설정됨
    if [[ "${SU_BINARY_PERM:0:1}" == "4" ]]; then
        # setuid 비트 설정됨 - 모든 사용자가 실행 가능
        # 이것이 기본 설정이므로, PAM 또는 그룹 제한이 필요
        true
    fi
    
    # 2. PAM 설정 확인 (pam_wheel 모듈)
    if [[ -f "$PAM_SU" ]]; then
        # pam_wheel.so 모듈 확인 (su 그룹에만 허용)
        if grep -q "pam_wheel\|pam_permit\|pam_deny" "$PAM_SU" 2>/dev/null; then
            # pam_wheel 또는 제한 정책이 설정됨
            if grep -q "pam_wheel" "$PAM_SU" 2>/dev/null; then
                PAM_WHEEL_CONFIGURED=true
                # pam_wheel.so trust 옵션 확인 (root는 암호 없이, 다른 사용자는 암호 필요)
                if grep "pam_wheel" "$PAM_SU" | grep -q "trust"; then
                    CURRENT_SETTING="pam_wheel.so trust"
                else
                    CURRENT_SETTING="pam_wheel.so"
                fi
            fi
        fi
    elif [[ -f "$PAM_SU_L" ]]; then
        if grep -q "pam_wheel" "$PAM_SU_L" 2>/dev/null; then
            PAM_WHEEL_CONFIGURED=true
        fi
    fi
    
    # 3. /etc/group에서 wheel 또는 sudo 그룹 확인
    if grep -q "^wheel:" "$GROUP_FILE" 2>/dev/null; then
        ALLOWED_GROUP="wheel"
        WHEEL_MEMBERS=$(grep "^wheel:" "$GROUP_FILE" | awk -F: '{print $4}')
        if [[ -n "$WHEEL_MEMBERS" ]]; then
            SU_GROUP_RESTRICTED=true
        fi
    elif grep -q "^sudo:" "$GROUP_FILE" 2>/dev/null; then
        ALLOWED_GROUP="sudo"
        SUDO_MEMBERS=$(grep "^sudo:" "$GROUP_FILE" | awk -F: '{print $4}')
        if [[ -n "$SUDO_MEMBERS" ]]; then
            SU_GROUP_RESTRICTED=true
        fi
    fi
    
    # 4. su 명령어 권한 상세 분석
    # Rocky/CentOS: wheel 그룹에만 su 사용 권한 부여 (4710 권한)
    # Ubuntu: sudo 그룹에 su 권한 부여
    
    # su 그룹 소유권 확인
    SU_GROUP=$(stat -c '%G' "$SU_BINARY" 2>/dev/null)
    
    # 권한 해석
    # 4XXX: setuid 비트 (root 권한으로 실행)
    # X7XX: owner rwx (root)
    # XX1X: group execute only
    # 4710: rws--x--- (owner=rwx, group=x, others=없음) - 권장
    # 4711: rwsr-x--x (everyone execute)
    
    if [[ "$SU_BINARY_PERM" == "4710" ]] || [[ "$SU_BINARY_PERM" == "4750" ]]; then
        if [[ "$SU_GROUP" == "wheel" ]] || [[ "$SU_GROUP" == "sudo" ]]; then
            SU_GROUP_RESTRICTED=true
        fi
    elif [[ "$SU_BINARY_PERM" == "4711" ]]; then
        # 모든 사용자가 실행 가능
        ISSUES+=("su 명령어 권한이 4711로 설정되어 있어 모든 사용자가 실행 가능합니다")
    fi
fi

# =============================================================================
# 최종 판정
# =============================================================================

if [[ "$SU_GROUP_RESTRICTED" == "true" ]] && [[ "$PAM_WHEEL_CONFIGURED" == "true" ]]; then
    STATUS="양호"
    MEMBERS_COUNT=$(echo "$ALLOWED_GROUP" | tr ',' '\n' | wc -l)
    CURRENT_STATE="su 명령어 사용이 ${ALLOWED_GROUP} 그룹에 속한 사용자만 허용하도록 제한되어 있습니다. (바이너리 권한: ${SU_BINARY_PERM}, 그룹 소유: ${SU_GROUP}, PAM 제한: pam_wheel)"
elif [[ "$SU_GROUP_RESTRICTED" == "true" ]] || [[ "$PAM_WHEEL_CONFIGURED" == "true" ]]; then
    STATUS="양호"
    RESTRICTION_METHOD=""
    [[ "$SU_GROUP_RESTRICTED" == "true" ]] && RESTRICTION_METHOD="그룹 제한(${ALLOWED_GROUP})"
    [[ "$PAM_WHEEL_CONFIGURED" == "true" ]] && RESTRICTION_METHOD="$RESTRICTION_METHOD PAM(pam_wheel)"
    CURRENT_STATE="su 명령어 사용이 제한되어 있습니다. 제한 방식: $RESTRICTION_METHOD (바이너리 권한: ${SU_BINARY_PERM})"
elif [[ ${#ISSUES[@]} -gt 0 ]]; then
    STATUS="취약"
    ISSUES_TEXT=$(IFS=', '; echo "${ISSUES[*]}")
    CURRENT_STATE="su 명령어 제한이 부적절합니다. 문제: $ISSUES_TEXT"
else
    STATUS="취약"
    CURRENT_STATE="su 명령어에 대한 사용자 제한이 적절히 설정되지 않았습니다. wheel 또는 sudo 그룹 기반의 제한을 적용하거나, PAM 모듈(pam_wheel)을 통한 제한 설정이 필요합니다."
fi

# =============================================================================
# 출력
# =============================================================================

output_json "$CHECK_CODE" "$STATUS" "$(escape_json_string "$CURRENT_STATE")"
