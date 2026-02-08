#!/bin/bash

################################################################################
# U-67: 로그 디렉터리 소유자 및 권한 설정
# 점검 내용: 로그에 대한 접근 통제 및 관리 여부 점검
# 판단 기준:
#   양호: 디렉터리 내 로그 파일의 소유자가 root이고, 권한이 644 이하인 경우
#   취약: 디렉터리 내 로그 파일의 소유자가 root가 아니거나, 권한이 644를 초과하는 경우
# 위험도: 상
################################################################################

status="양호"
current_state=""
vuln_reasons=""
checked_files=0
vuln_count=0

# 전역 결과 변수 
g_result_msg=""
g_result_status=""

# 임시 파일 생성
TMP_FILE_LIST="/tmp/log_check_$$_files.txt"

# 스크립트 종료 시 임시 파일 삭제
trap 'rm -f "$TMP_FILE_LIST"' EXIT

# 로그 파일 권한 점검 함수
check_log_file() {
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
    if [ "$u_perm" != "6" ] && [ "$u_perm" != "4" ]; then
        is_vuln=true
        file_vuln_msg="${file_vuln_msg}User권한이상($u_perm) "
    fi
    
    # 4. Group 권한 체크
    if [ "$g_perm" != "4" ] && [ "$g_perm" != "0" ]; then
        is_vuln=true
        file_vuln_msg="${file_vuln_msg}Group권한이상($g_perm) "
    fi
    
    # 5. Other 권한 체크
    if [ "$o_perm" != "4" ] && [ "$o_perm" != "0" ]; then
        is_vuln=true
        file_vuln_msg="${file_vuln_msg}Other권한이상($o_perm) "
    fi
    
    # 결과 반환
    if [ "$is_vuln" = true ]; then
        echo "VULN:$file_vuln_msg"
        return 1
    else
        return 0
    fi
}

# 디렉토리 내 로그 파일들 점검 함수
# ★★★ 핵심 수정: 결과를 전역 변수로 반환 ★★★
check_log_directory() {
    local dir="$1"
    local dir_vuln_files=""
    local dir_vuln_count=0
    local dir_ok_count=0
    
    # 디렉토리가 존재하지 않으면 스킵
    if [ ! -d "$dir" ]; then
        g_result_status="NOT_EXISTS"
        g_result_msg=""
        return 0
    fi
    
    # 임시 파일 초기화
    > "$TMP_FILE_LIST"
    
    # 로그 파일 찾기
    find "$dir" -maxdepth 1 -type f \( \
        -name "*.log" -o \
        -name "*.log.*" -o \
        -name "*.log-*" -o \
        -name "messages" -o \
        -name "messages-*" -o \
        -name "secure" -o \
        -name "secure-*" -o \
        -name "syslog" -o \
        -name "syslog-*" -o \
        -name "auth.log" -o \
        -name "auth.log.*" -o \
        -name "kern.log" -o \
        -name "kern.log.*" -o \
        -name "firewalld" -o \
        -name "firewalld-*" -o \
        -name "chrony" -o \
        -name "maillog" -o \
        -name "maillog-*" -o \
        -name "cron" -o \
        -name "cron-*" -o \
        -name "spooler" -o \
        -name "spooler-*" -o \
        -name "boot.log" -o \
        -name "boot.log-*" -o \
        -name "yum.log" -o \
        -name "dnf.*log" -o \
        -name "dnf.*log.*" -o \
        -name "hawkey.log" -o \
        -name "hawkey.log-*" -o \
        -name "*.gz" \
    \) -print 2>/dev/null > "$TMP_FILE_LIST"
    
    # 파일별로 점검
    while IFS= read -r logfile; do
        # ★★★ 전역 변수 직접 증가 ★★★
        checked_files=$((checked_files + 1))
        
        file_result=$(check_log_file "$logfile")
        
        if echo "$file_result" | grep -q "^VULN:"; then
            vuln_detail="${file_result#VULN:}"
            dir_vuln_files="${dir_vuln_files}[$(basename "$logfile"): ${vuln_detail}] "
            dir_vuln_count=$((dir_vuln_count + 1))
        else
            dir_ok_count=$((dir_ok_count + 1))
        fi
    done < "$TMP_FILE_LIST"
    
    # ★★★ 결과를 전역 변수에 저장 ★★★
    if [ "$dir_vuln_count" -gt 0 ]; then
        g_result_status="VULN"
        g_result_msg="${dir_vuln_count}개 취약 파일:${dir_vuln_files}"
        return 1
    elif [ "$dir_ok_count" -gt 0 ]; then
        g_result_status="OK"
        g_result_msg="${dir_ok_count}개 파일 양호"
        return 0
    else
        g_result_status="EMPTY"
        g_result_msg=""
        return 0
    fi
}

# 메인 점검 로직
all_ok_status=""
total_ok_files=0

# /var/log 디렉토리 점검
if [ -d "/var/log" ]; then
    # ★★★ 명령 치환 제거: 함수를 직접 호출하고 전역 변수로 결과 받기 ★★★
    check_log_directory "/var/log"
    
    if [ "$g_result_status" = "VULN" ]; then
        status="취약"
        vuln_reasons="${vuln_reasons}[/var/log: ${g_result_msg}] "
        vuln_count=$((vuln_count + 1))
    elif [ "$g_result_status" = "OK" ]; then
        all_ok_status="${all_ok_status}[/var/log: ${g_result_msg}] "
        ok_files=$(echo "$g_result_msg" | grep -o '[0-9]\+' | head -1)
        total_ok_files=$((total_ok_files + ok_files))
    fi
else
    status="점검 불가"
    current_state="/var/log 디렉토리 없음"
    printf "%s\n%s\n" "$status" "$current_state"
    exit 0
fi

# /var/log/audit 디렉토리 점검
if [ -d "/var/log/audit" ]; then
    check_log_directory "/var/log/audit"
    
    if [ "$g_result_status" = "VULN" ]; then
        status="취약"
        vuln_reasons="${vuln_reasons}[/var/log/audit: ${g_result_msg}] "
        vuln_count=$((vuln_count + 1))
    elif [ "$g_result_status" = "OK" ]; then
        all_ok_status="${all_ok_status}[/var/log/audit: ${g_result_msg}] "
        ok_files=$(echo "$g_result_msg" | grep -o '[0-9]\+' | head -1)
        total_ok_files=$((total_ok_files + ok_files))
    fi
fi

# 최종 결과 생성
if [ "$checked_files" -eq 0 ]; then
    status="점검 불가"
    current_state="점검 대상 로그 파일 없음"
elif [ "$status" = "양호" ]; then
    current_state="모든 로그 파일 소유자(root) 및 권한(644 이하) 양호 (총 ${total_ok_files}개 파일): ${all_ok_status}"
else
    current_state="취약 로그 파일 발견 (총 ${vuln_count}개 디렉토리):${vuln_reasons}"
fi

# 결과 출력
printf "%s\n%s\n" "$status" "$current_state"
exit 0