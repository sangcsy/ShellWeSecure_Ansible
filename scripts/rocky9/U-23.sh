#!/bin/bash

################################################################################
# KISA 취약점 분석: U-23
# 항목명: SUID, SGID, Sticky bit 설정 파일 점검
# 점검 내용: 불필요한 SUID, SGID, Sticky bit가 설정된 파일이 있는지 점검
# 판단 기준:
#   양호: 주요 실행 파일의 권한에 SUID와 SGID에 대한 설정이 부여되어 있지 않은 경우
#   취약: 주요 실행 파일의 권한에 SUID와 SGID에 대한 설정이 부여된 경우
# 위험도: 상
################################################################################

status="수동 확인 필요"
current_state=""

# 1. SUID/SGID 파일 검색
result_text=$(find / -user root -type f \( -perm -04000 -o -perm -02000 \) -xdev -print 2>/dev/null)

# 2. 결과 분석
# 파일 개수 확인
if [ -z "$result_text" ]; then
    # 검색 결과가 비어있는 경우
    count=0
else
    # 검색 결과가 있는 경우 라인 수(개수) 카운트
    # 변수 내용을 echo로 출력하여 wc -l로 전달
    count=$(echo "$result_text" | wc -l)
fi

# 주요 위험 파일(예: 쉘, 편집기, 임시폴더 내 파일) 퀵 스캔
# 해킹 시 주로 사용되는 패턴 검색
dangerous_patterns="/tmp/|/var/tmp/|/vi$|/vim$|/sh$|/bash$|/csh$|/ksh$"
detected_danger=$(grep -E "$dangerous_patterns" "$RESULT_FILE" | head -1)

if [ -n "$detected_danger" ]; then
    # 명백히 위험한 파일이 발견된 경우
    status="취약"
    current_state="위험한 SUID 파일 발견: $detected_danger 등 (상세: $RESULT_FILE)"
elif [ "$count" -gt 0 ]; then
    # 파일은 있지만 명백한 위험 패턴이 없는 경우 -> 관리자 확인 필요
    status="수동 확인 필요"
    current_state="SUID/SGID 설정 파일 ${count}개 발견. 목록($RESULT_FILE) 검토 요망"
else
    # 이론상 0개일 수는 없지만 로직상 처리
    status="양호"
    current_state="SUID/SGID 설정 파일 없음"
fi

# 결과 출력
printf "%s\n%s\n" "$status" "$current_state"