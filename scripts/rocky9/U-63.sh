#!/bin/bash

################################################################################
# U-63: sudo 명령어 접근 관리
# 점검 내용: /etc/sudoers 파일 권한 적절성 여부 점검
# 판단 기준:
#   양호: /etc/sudoers 파일 소유자가 root이고, 파일 권한이 640 이하인 경우
#   취약: /etc/sudoers 파일 소유자가 root가 아니거나, 파일 권한이 640을 초과하는 경우
# 위험도: 상
################################################################################

status="양호"
current_state=""
vuln_reasons=""
checked_files=0
vuln_count=0

# 점검 대상 파일 목록
TARGET_FILES=(
    "/etc/sudoers"
    "/etc/sudoers.d"
)

# sudoers 파일 권한 점검 함수
check_sudoers_file() {
    local file="$1"
    local is_vuln=false
    local file_vuln_msg=""
    
    # 소유자 확인
    local owner=$(stat -c "%U" "$file" 2>/dev/null)
    
    # 권한 확인
    local raw_perm=$(stat -c "%a" "$file" 2>/dev/null)
    local perm=$(printf "%04d" "$raw_perm")
    
    # 권한 문자열 분리
    local s_perm="${perm:0:1}"  # 특수 권한
    local u_perm="${perm:1:1}"  # User
    local g_perm="${perm:2:1}"  # Group
    local o_perm="${perm:3:1}"  # Other
    
    # 1. Owner 체크 (root만 허용)
    if [ "$owner" != "root" ]; then
        is_vuln=true
        file_vuln_msg="${file_vuln_msg}소유자위반($owner) "
    fi
    
    # 2. 특수 권한 체크
    if [ "$s_perm" != "0" ]; then
        is_vuln=true
        file_vuln_msg="${file_vuln_msg}특수권한발견($s_perm) "
    fi
    
    # 3. User 권한 체크
    # 640 이하 기준: User는 읽기(4) 또는 읽기+쓰기(6)만 허용
    if [ "$u_perm" != "6" ] && [ "$u_perm" != "4" ]; then
        is_vuln=true
        file_vuln_msg="${file_vuln_msg}User권한이상($u_perm) "
    fi
    
    # 4. Group 권한 체크
    # 640 이하 기준: Group은 읽기(4) 또는 권한없음(0)만 허용
    if [ "$g_perm" != "4" ] && [ "$g_perm" != "0" ]; then
        is_vuln=true
        file_vuln_msg="${file_vuln_msg}Group권한이상($g_perm) "
    fi
    
    # 5. Other 권한 체크
    # 640 이하 기준: Other는 권한없음(0)만 허용
    if [ "$o_perm" != "0" ]; then
        is_vuln=true
        file_vuln_msg="${file_vuln_msg}Other권한노출($o_perm) "
    fi
    
    # 결과 반환
    if [ "$is_vuln" = true ]; then
        echo "VULN:$file_vuln_msg"
        return 1
    else
        echo "OK:소유자(root) 및 권한($perm) 적절"
        return 0
    fi
}

# 메인 점검 로직 
all_ok_status=""

# 1. /etc/sudoers 파일 점검
if [ -f "/etc/sudoers" ]; then
    checked_files=$((checked_files + 1))
    
    sudoers_result=$(check_sudoers_file "/etc/sudoers")
    
    if echo "$sudoers_result" | grep -q "^VULN:"; then
        status="취약"
        vuln_detail="${sudoers_result#VULN:}"
        vuln_reasons="${vuln_reasons}[/etc/sudoers: ${vuln_detail}] "
        vuln_count=$((vuln_count + 1))
    elif echo "$sudoers_result" | grep -q "^OK:"; then
        ok_detail="${sudoers_result#OK:}"
        all_ok_status="${all_ok_status}[/etc/sudoers: ${ok_detail}] "
    fi
else
    status="점검 불가"
    current_state="/etc/sudoers 파일 없음"
    printf "%s\n%s\n" "$status" "$current_state"
    exit 0
fi

# 2. /etc/sudoers.d 디렉토리 내 파일들 점검
if [ -d "/etc/sudoers.d" ]; then
    # sudoers.d 디렉토리 자체 권한 점검
    checked_files=$((checked_files + 1))
    
    sudoers_d_result=$(check_sudoers_file "/etc/sudoers.d")
    
    if echo "$sudoers_d_result" | grep -q "^VULN:"; then
        status="취약"
        vuln_detail="${sudoers_d_result#VULN:}"
        vuln_reasons="${vuln_reasons}[/etc/sudoers.d/: ${vuln_detail}] "
        vuln_count=$((vuln_count + 1))
    elif echo "$sudoers_d_result" | grep -q "^OK:"; then
        ok_detail="${sudoers_d_result#OK:}"
        all_ok_status="${all_ok_status}[/etc/sudoers.d/: ${ok_detail}] "
    fi
    
    # sudoers.d 디렉토리 내부 파일들 점검
    # README, .swp, ~ 백업 파일 등은 제외
    for sudoers_file in /etc/sudoers.d/*; do
        # 디렉토리나 특수 파일 제외
        if [ ! -f "$sudoers_file" ]; then
            continue
        fi
        
        # 파일명 추출 (local 제거)
        filename=$(basename "$sudoers_file")
        
        # README, 백업 파일, 숨김 파일 제외
        if [ "$filename" = "README" ] || \
           echo "$filename" | grep -q '\.swp$' || \
           echo "$filename" | grep -q '~$' || \
           echo "$filename" | grep -q '^\.' ; then
            continue
        fi
        
        checked_files=$((checked_files + 1))
        
        file_result=$(check_sudoers_file "$sudoers_file")
        
        if echo "$file_result" | grep -q "^VULN:"; then
            status="취약"
            vuln_detail="${file_result#VULN:}"
            vuln_reasons="${vuln_reasons}[$sudoers_file: ${vuln_detail}] "
            vuln_count=$((vuln_count + 1))
        elif echo "$file_result" | grep -q "^OK:"; then
            ok_detail="${file_result#OK:}"
            all_ok_status="${all_ok_status}[$sudoers_file: ${ok_detail}] "
        fi
    done
fi

# 최종 결과 생성
if [ "$checked_files" -eq 0 ]; then
    status="점검 불가"
    current_state="sudoers 관련 파일 없음"
elif [ "$status" = "양호" ]; then
    current_state="모든 sudoers 파일 소유자 및 권한(640 이하) 양호: ${all_ok_status}"
else
    current_state="취약 설정 발견(총 ${vuln_count}개):${vuln_reasons}"
fi

# 결과 출력
printf "%s\n%s\n" "$status" "$current_state"
exit 0