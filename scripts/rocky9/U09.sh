#!/bin/bash

################################################################################
# KISA 취약점 분석: U-09
# 항목명: 계정이 존재하지 않는 GID 금지
# 점검 내용: 불필요한 그룹 또는 고아 그룹(orphaned group) 존재 여부 점검
# 판단 기준:
#   양호: 불필요한 그룹이 제거된 경우
#   취약: 불필요한 그룹이 존재하는 경우
#   수동 확인 필요: 의심 그룹 발견
# 점검 대상: /etc/group, /etc/passwd
# 위험도: 중
################################################################################

# 스크립트 디렉토리
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/common.sh"

# root 권한 확인
check_root

# 점검 코드
CHECK_CODE="U-09"

# 결과 변수
STATUS=""
CURRENT_STATE=""

# 설정 파일 경로
GROUP_FILE="/etc/group"
PASSWD_FILE="/etc/passwd"

# =============================================================================
# 필수 시스템 그룹 목록
# =============================================================================
declare -a ESSENTIAL_GROUPS=(
    "root"
    "bin"
    "daemon"
    "sys"
    "adm"
    "tty"
    "disk"
    "lp"
    "mem"
    "kmem"
    "wheel"
    "cdrom"
    "sudo"
    "audio"
    "dip"
    "plugdev"
    "systemd-journal"
    "systemd-network"
    "systemd-resolve"
    "input"
    "nogroup"
    "nobody"
)

# =============================================================================
# 점검 로직
# =============================================================================

if [[ ! -f "$GROUP_FILE" ]] || [[ ! -f "$PASSWD_FILE" ]]; then
    STATUS="수동 확인 필요"
    CURRENT_STATE="$GROUP_FILE 또는 $PASSWD_FILE 파일을 찾을 수 없습니다."
else
    
    # 모든 그룹 목록 저장
    declare -A GROUP_LIST=()      # 그룹명 => GID
    declare -A GROUP_USAGE=()     # 그룹명 => 사용 여부 (true/false)
    declare -a ORPHANED_GROUPS=() # 사용되지 않는 그룹
    declare -a SUSPICIOUS_GROUPS=() # 의심 그룹
    
    # 1. /etc/group 파일 분석 및 모든 그룹 목록 생성
    while IFS=':' read -r groupname password gid members; do
        # 공백 라인 또는 주석 스킵
        [[ -z "$groupname" ]] && continue
        [[ "$groupname" =~ ^# ]] && continue
        
        GROUP_LIST["$groupname"]="$gid"
        GROUP_USAGE["$groupname"]=false
    done < "$GROUP_FILE"
    
    # 2. /etc/passwd 파일을 통해 그룹 사용 여부 확인
    while IFS=':' read -r username password uid gid gecos home shell; do
        # 공백 라인 또는 주석 스킵
        [[ -z "$username" ]] && continue
        [[ "$username" =~ ^# ]] && continue
        
        # gid 필드의 그룹명 찾기
        gid_group_name=$(grep ":$gid$" "$GROUP_FILE" 2>/dev/null | cut -d: -f1 | head -1)
        if [[ -n "$gid_group_name" ]]; then
            GROUP_USAGE["$gid_group_name"]=true
        fi
    done < "$PASSWD_FILE"
    
    # 3. 그룹 멤버십 확인 (groups 필드)
    while IFS=':' read -r groupname password gid members; do
        # 공백 라인 또는 주석 스킵
        [[ -z "$groupname" ]] && continue
        [[ "$groupname" =~ ^# ]] && continue
        
        # 멤버가 있으면 사용 중
        if [[ -n "$members" ]]; then
            GROUP_USAGE["$groupname"]=true
        fi
    done < "$GROUP_FILE"
    
    # 4. 사용되지 않는 그룹 찾기
    for group_name in "${!GROUP_LIST[@]}"; do
        group_gid="${GROUP_LIST[$group_name]}"
        is_used="${GROUP_USAGE[$group_name]}"
        
        # 필수 시스템 그룹은 제외
        is_essential=false
        for essential_group in "${ESSENTIAL_GROUPS[@]}"; do
            if [[ "$group_name" == "$essential_group" ]]; then
                is_essential=true
                break
            fi
        done
        
        if [[ "$is_essential" == "true" ]]; then
            # 필수 그룹은 사용하지 않아도 괜찮음
            continue
        fi
        
        if [[ "$is_used" == "false" ]]; then
            # 사용되지 않는 비필수 그룹
            if [[ "$group_gid" -lt 1000 ]]; then
                # 시스템 그룹인데 불필요한 경우
                ORPHANED_GROUPS+=("$group_name(GID=$group_gid)")
            else
                # 일반 그룹인데 사용되지 않는 경우
                ORPHANED_GROUPS+=("$group_name(GID=$group_gid)")
            fi
        fi
    done
    
    # =============================================================================
    # 최종 판정
    # =============================================================================
    
    TOTAL_GROUPS=${#GROUP_LIST[@]}
    ORPHANED_COUNT=${#ORPHANED_GROUPS[@]}
    
    if [[ "$ORPHANED_COUNT" -eq 0 ]]; then
        STATUS="양호"
        CURRENT_STATE="불필요한 고아 그룹이 발견되지 않았습니다. (총 그룹 수: $TOTAL_GROUPS개, 모두 활성 사용 중)"
    elif [[ "$ORPHANED_COUNT" -le 3 ]]; then
        STATUS="수동 확인 필요"
        ORPHANED_LIST=$(IFS=', '; echo "${ORPHANED_GROUPS[*]}")
        CURRENT_STATE="$ORPHANED_COUNT개의 고아 그룹이 발견되었습니다. 현재 사용 중인지 확인 후 필요시 삭제하세요: $ORPHANED_LIST"
    else
        STATUS="취약"
        ORPHANED_LIST=$(IFS=', '; echo "${ORPHANED_GROUPS[*]}")
        CURRENT_STATE="$ORPHANED_COUNT개의 불필요한 고아 그룹이 존재합니다. 해당 그룹: $ORPHANED_LIST"
    fi
fi

# =============================================================================
# 출력
# =============================================================================

output_json "$CHECK_CODE" "$STATUS" "$(escape_json_string "$CURRENT_STATE")"
