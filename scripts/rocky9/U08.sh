#!/bin/bash

################################################################################
# KISA 취약점 분석: U-08
# 항목명: 관리자 그룹에 최소한의 계정 포함
# 점검 내용: 시스템 관리자 그룹(wheel/sudo)에 최소한의 계정만 존재하는지 점검
# 판단 기준:
#   양호: 관리자 그룹에 불필요한 계정이 등록되지 않은 경우
#   취약: 관리자 그룹에 불필요한 계정이 등록된 경우
#   수동 확인 필요: 의심 계정 발견
# 점검 대상: /etc/group (wheel, sudo, root, bin, sys 등)
# 위험도: 상
################################################################################

# 스크립트 디렉토리
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/common.sh"

# root 권한 확인
check_root

# 점검 코드
CHECK_CODE="U-08"

# 결과 변수
STATUS=""
CURRENT_STATE=""

# 설정 파일 경로
GROUP_FILE="/etc/group"
PASSWD_FILE="/etc/passwd"

# OS 타입 판단
OS_TYPE=$(get_os_type)

# =============================================================================
# 점검 로직
# =============================================================================

if [[ ! -f "$GROUP_FILE" ]]; then
    STATUS="수동 확인 필요"
    CURRENT_STATE="$GROUP_FILE 파일을 찾을 수 없습니다."
else
    
    # 관리자 그룹 목록 (OS별로 다름)
    if [[ "$OS_TYPE" == "rocky" ]]; then
        ADMIN_GROUPS=("wheel" "root" "bin" "sys")
    elif [[ "$OS_TYPE" == "ubuntu" ]]; then
        ADMIN_GROUPS=("sudo" "root" "bin" "sys")
    else
        ADMIN_GROUPS=("wheel" "sudo" "root" "bin" "sys")
    fi
    
    # 분석 결과 저장
    declare -A GROUP_MEMBERS     # 그룹별 멤버 목록
    declare -a SUSPICIOUS_GROUPS # 의심 그룹
    declare -a EXCESSIVE_MEMBERS # 과도한 멤버를 가진 그룹
    
    # /etc/group 파일 분석
    # 형식: groupname:password:gid:members
    while IFS=':' read -r groupname password gid members; do
        # 공백 라인 또는 주석 스킵
        [[ -z "$groupname" ]] && continue
        [[ "$groupname" =~ ^# ]] && continue
        
        # 관리자 그룹인지 확인
        is_admin_group=false
        for admin_grp in "${ADMIN_GROUPS[@]}"; do
            if [[ "$groupname" == "$admin_grp" ]]; then
                is_admin_group=true
                break
            fi
        done
        
        if [[ "$is_admin_group" == "true" ]]; then
            # 멤버 목록 저장
            if [[ -n "$members" ]]; then
                GROUP_MEMBERS["$groupname"]="$members"
                
                # 멤버 개수 계산
                member_count=$(echo "$members" | tr ',' '\n' | wc -l)
                
                # 관리자 그룹의 적절한 크기 판단
                # wheel, sudo: 1-3명 (필요시만)
                # root, bin, sys: 1명 (보통 root만)
                
                case "$groupname" in
                    "wheel"|"sudo")
                        if [[ "$member_count" -gt 5 ]]; then
                            EXCESSIVE_MEMBERS+=("$groupname($member_count명)")
                        fi
                        ;;
                    "root"|"bin"|"sys")
                        # 이 그룹들은 멤버가 있어서는 안 됨
                        if [[ "$member_count" -gt 0 ]]; then
                            SUSPICIOUS_GROUPS+=("$groupname: $members")
                        fi
                        ;;
                esac
            fi
        fi
    done < "$GROUP_FILE"
    
    # =============================================================================
    # 최종 판정
    # =============================================================================
    
    TOTAL_SUSPICIOUS=$((${#SUSPICIOUS_GROUPS[@]} + ${#EXCESSIVE_MEMBERS[@]}))
    
    if [[ "$TOTAL_SUSPICIOUS" -gt 0 ]]; then
        if [[ ${#SUSPICIOUS_GROUPS[@]} -gt 0 ]]; then
            STATUS="취약"
            SUSPICIOUS_TEXT=$(IFS=', '; echo "${SUSPICIOUS_GROUPS[*]}")
            CURRENT_STATE="root/bin/sys 등 시스템 관리 그룹에 불필요한 멤버가 등록되어 있습니다: $SUSPICIOUS_TEXT"
        elif [[ ${#EXCESSIVE_MEMBERS[@]} -gt 0 ]]; then
            STATUS="수동 확인 필요"
            EXCESSIVE_TEXT=$(IFS=', '; echo "${EXCESSIVE_MEMBERS[*]}")
            CURRENT_STATE="관리자 그룹($EXCESSIVE_TEXT)에 과도한 멤버가 등록되어 있습니다. 현재 멤버의 적절성을 확인하세요."
        fi
    else
        # 추가 분석: wheel 또는 sudo 그룹의 멤버 확인
        PRIMARY_ADMIN_GROUP=""
        PRIMARY_MEMBERS=""
        
        if [[ -n "${GROUP_MEMBERS[wheel]}" ]]; then
            PRIMARY_ADMIN_GROUP="wheel"
            PRIMARY_MEMBERS="${GROUP_MEMBERS[wheel]}"
        elif [[ -n "${GROUP_MEMBERS[sudo]}" ]]; then
            PRIMARY_ADMIN_GROUP="sudo"
            PRIMARY_MEMBERS="${GROUP_MEMBERS[sudo]}"
        fi
        
        if [[ -n "$PRIMARY_ADMIN_GROUP" ]]; then
            MEMBER_COUNT=$(echo "$PRIMARY_MEMBERS" | tr ',' '\n' | grep -v '^[[:space:]]*$' | wc -l)
            STATUS="양호"
            CURRENT_STATE="관리자 그룹($PRIMARY_ADMIN_GROUP)에 최소한의 계정만 등록되어 있습니다. (멤버: $PRIMARY_MEMBERS)"
        else
            # wheel/sudo 그룹이 없거나 비어있는 경우
            STATUS="양호"
            CURRENT_STATE="관리자 그룹에 불필요한 계정이 등록되지 않았습니다. (시스템은 root 권한으로 관리됨)"
        fi
    fi
fi

# =============================================================================
# 출력
# =============================================================================

output_json "$CHECK_CODE" "$STATUS" "$(escape_json_string "$CURRENT_STATE")"
