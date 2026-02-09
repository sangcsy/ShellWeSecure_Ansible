#!/bin/bash

################################################################################
# KISA 취약점 분석: U-22
# 항목명: /etc/services 파일 소유자 및 권한 설정
# 점검 내용: /etc/services 파일의 소유자가 root(또는 bin, sys)이고 권한이 644 이하인지 점검
# 판단 기준:
#   양호: /etc/services 파일의 소유자가 root(또는 bin, sys)이고, 권한이 644 이하인 경우
#   취약: /etc/services 파일의 소유자가 root(또는 bin, sys)가 아니거나, 권한이 644 이하가 아닌 경우
# 위험도: 상
################################################################################

status="양호"
current_state=""
TARGET_FILE="/etc/services"
vuln_reasons=""

# 1. 파일 존재 여부 확인
if [ ! -f "$TARGET_FILE" ]; then
    status="점검 불가"
    current_state="파일이 존재하지 않음: $TARGET_FILE"
else
    # 2. 소유자 및 권한 가져오기 (stat 명령어)
    # read 명령어로 변수 분리
    raw_perm=$(stat -c "%a" "$TARGET_FILE")
    perm=$(printf "%04d" "$raw_perm")

    s_perm="${perm:0:1}" # 특수 권한 (SUID/SGID/Sticky)
    u_perm="${perm:1:1}" # User (소유자)
    g_perm="${perm:2:1}" # Group
    o_perm="${perm:3:1}" # Other

    is_vuln=false

    # 3. 소유자 점검 (root, bin, sys 허용)
    if [[ "$owner" != "root" && "$owner" != "bin" && "$owner" != "sys" ]]; then
        is_vuln=true
    fi

    # 4. 권한 점검 (644 이상 취약)
    # 특수 권한 체크
    if [[ "$s_perm" != "0" ]]; then
        is_vuln=true
        vuln_reasons+="[특수권한 설정됨($s_perm)] "
    fi

    # User 권한 체크
    if [[ "$u_perm" != "6" && "$u_perm" != "4" ]]; then
        is_vuln=true
        vuln_reasons+="[User권한 이상($u_perm:실행권한 등 포함)] "
    fi

    # Group 권한 체크
    if [[ "$g_perm" != "4" && "$g_perm" != "0" ]]; then
        is_vuln=true
        vuln_reasons+="[Group권한 이상($g_perm)] "
    fi

    # Other 권한 체크
    if [[ "$o_perm" != "4" && "$o_perm" != "0" ]]; then
        is_vuln=true
        vuln_reasons+="[Other권한 이상($o_perm)] "
    fi

    # 결과 판정
    if [ "$is_vuln" = true ]; then
        status="취약"
        current_state="/etc/services 설정 미흡: ${vuln_reasons} (현재권한: $raw_perm)"
    else
        status="양호"
        current_state="/etc/services 소유자($owner) 및 권한($raw_perm) 이상 없음"
    fi
fi

# 결과 출력
printf "%s\n%s\n" "$status" "$current_state"