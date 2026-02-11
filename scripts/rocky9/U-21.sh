#!/bin/bash

################################################################################
# KISA 취약점 분석: U-21
# 항목명: /etc/(r)syslog.conf 파일 소유자 및 권한 설정
# 점검 내용: syslog 관련 설정 파일의 소유자가 root이고 권한이 640 이하인지 점검
# 판단 기준:
#   양호: /etc/(r)syslog.conf 파일의 소유자가 root(또는 bin, sys)이고, 권한이 640 이하인 경우
#   취약: /etc/(r)syslog.conf 파일의 소유자가 root(또는 bin, sys)가 아니거나, 권한이 640 이하가 아닌 경우
# 위험도: 상
################################################################################

status="양호"
current_state=""
checked_files=0
vuln_reasons=""

# 점검 대상 파일 목록 (syslog, rsyslog, syslog-ng)
TARGET_FILES=("/etc/syslog.conf" "/etc/rsyslog.conf" "/etc/syslog-ng.conf")

for file in "${TARGET_FILES[@]}"; do
  if [ -f "$file" ]; then
    ((checked_files++))
    
    # 소유자 확인
    owner=$(stat -c "%U" "$file" 2>/dev/null)
    # 권한 확인
    raw_perm=$(stat -c "%a" "$file" 2>/dev/null)

    if [[ -z "$owner" || -z "$raw_perm" ]]; then
        status="점검 불가"
        current_state="stat 실패(${file} 메타정보 확인 불가)"
        printf "%s\n%s\n" "$status" "$current_state"
        exit 0
    fi

    perm=$(printf "%04d" "$raw_perm")

    # 권한 문자열 분리 (Bash 슬라이싱)
    s_perm="${perm:0:1}" # 특수 권한
    u_perm="${perm:1:1}" # User
    g_perm="${perm:2:1}" # Group
    o_perm="${perm:3:1}" # Other

    is_vuln=false
    file_vuln_msg=""

    # Owner 체크 (root, bin, sys 허용)
    if [[ "$owner" != "root" && "$owner" != "bin" && "$owner" != "sys" ]]; then
      is_vuln=true
      file_vuln_msg+="[소유자위반($owner)] "
    fi

    # 특수 권한 체크
    if [[ "$s_perm" != "0" ]]; then
      is_vuln=true
      file_vuln_msg+="[특수권한발견($s_perm)] "
    fi

    # User 권한 체크
    # 설정 파일이므로 읽기(4) 또는 읽기/쓰기(6)만 허용. (실행 권한 등 불허)
    if [[ "$u_perm" != "6" && "$u_perm" != "4" ]]; then
      is_vuln=true
      file_vuln_msg+="[User권한이상($u_perm)] "
    fi

    # Group 권한 체크
    # 640 이하 기준이므로, 그룹은 읽기(4) 또는 권한없음(0)만 허용. (쓰기/실행 불허)
    if [[ "$g_perm" != "4" && "$g_perm" != "0" ]]; then
      is_vuln=true
      file_vuln_msg+="[Group권한이상($g_perm)] "
    fi

    # Other 권한 체크
    if [[ "$o_perm" != "0" ]]; then
      is_vuln=true
      file_vuln_msg+="[Other권한노출($o_perm)] "
    fi

    # 파일별 결과 집계
    if [ "$is_vuln" = true ]; then
      status="취약"
      vuln_reasons="${vuln_reasons} [${file} : ${file_vuln_msg}]"
    fi
  fi
done

if [ "$checked_files" -eq 0 ]; then
  status="점검 불가"
  current_state="syslog 관련 설정 파일 없음"
elif [ "$status" == "양호" ]; then
  current_state="모든 syslog 파일 소유자 및 권한(640 이하, Strict) 양호"
else
  current_state="취약 설정 발견:${vuln_reasons}"
fi

printf "%s\n%s\n" "$status" "$current_state"