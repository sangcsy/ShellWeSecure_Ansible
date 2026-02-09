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
vuln_reasons=()

# 1. 파일 존재 여부 확인
if [ ! -f "$TARGET_FILE" ]; then
    status="점검 불가"
    current_state="파일이 존재하지 않음: $TARGET_FILE"
else
    # 2. 소유자 및 권한 가져오기 (stat 명령어)
    owner=$(stat -c "%U" "$TARGET_FILE" 2>/dev/null) # owner 변수 정의
    # read 명령어로 변수 분리
    raw_perm=$(stat -c "%a" "$TARGET_FILE")

    # stat 실패 처리 로직 추가
    if [[ -z "$owner" || -z "$raw_perm" ]]; then
        status="점검 불가"
        current_state="stat 실패(/etc/services 메타정보 확인 불가)"
        printf "%s\n%s\n" "$status" "$current_state"
        exit 0
    fi
    perm=$(printf "%04d" "$raw_perm")

    s_perm="${perm:0:1}" # 특수 권한 (SUID/SGID/Sticky)
    u_perm="${perm:1:1}" # User (소유자)
    g_perm="${perm:2:1}" # Group
    o_perm="${perm:3:1}" # Other

    is_vuln=false

    # 소유자 체크 (root, bin, sys 허용) + 취약 사유 누적
    if [[ "$owner" != "root" && "$owner" != "bin" && "$owner" != "sys" ]]; then
      is_vuln=true
      vuln_reasons+=("소유자 위반(owner=${owner})")
    fi

    # 4. 권한 점검 (644 초과 취약)
    # 특수 권한 체크
    if [[ "$s_perm" != "0" ]]; then
      is_vuln=true
      vuln_reasons+="[특수권한 설정됨($s_perm)] "
    fi

    # User: 실행권한 있으면 취약
    if (( (u_perm & 1) != 0 )); then
      is_vuln=true
      vuln_reasons+=("User 실행권한 존재(${u_perm})")
    fi

    # Group: 쓰기 또는 실행권한 있으면 취약
    if (( (g_perm & 3) != 0 )); then
      is_vuln=true
      vuln_reasons+=("Group 권한 과다(${g_perm})")
    fi

    # Other: 쓰기 또는 실행권한 있으면 취약
    if (( (o_perm & 3) != 0 )); then
      is_vuln=true
      vuln_reasons+=("Other 권한 과다(${o_perm})")
    fi

    # 결과 판정
    if [ "$is_vuln" = true ]; then
        status="취약"
        current_state="/etc/services 설정 미흡: $(IFS=', '; echo "${vuln_reasons[*]}") (현재권한: $raw_perm)"
    else
        status="양호"
        current_state="/etc/services 소유자($owner) 및 권한($raw_perm) 이상 없음"
    fi
fi

# 결과 출력
printf "%s\n%s\n" "$status" "$current_state"