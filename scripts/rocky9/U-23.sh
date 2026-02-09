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
RESULT_FILE="/tmp/u23_suid_sgid_result.txt"
MAX_SHOW=15

# SUID/SGID/Sticky 파일 검색
find / -xdev -type f \( -perm -04000 -o -perm -02000 -o -perm -01000 \) \
    -user root 2>/dev/null > "$RESULT_FILE"

# 파일 개수 확인
count=$(wc -l < "$RESULT_FILE")

# 주요 위험 파일 패턴
dangerous_patterns="/tmp/|/var/tmp/|/vi$|/vim$|/sh$|/bash$|/csh$|/ksh$"
# 위험 패턴 중 하나라도 포함된 경우 취약로 판단
detected_danger=$(grep -E "$dangerous_patterns" "$RESULT_FILE" | head -1)

# 결과 분석
if [ "$count" -eq 0 ]; then
    status="양호"
    current_state="SUID/SGID 설정 파일 없음"

elif [ -n "$detected_danger" ]; then
    status="취약"
    current_state="위험한 SUID/SGID 설정 파일 발견: $detected_danger"

else
    status="수동 확인 필요"

    if [ "$count" -le "$MAX_SHOW" ]; then
        file_list=$(sed 's/^/ - /' "$RESULT_FILE" | tr '\n' '; ')
        current_state="SUID/SGID/Sticky 설정 파일 ${count}개 발견: ${file_list}"
    else
        shown_list=$(head -n "$MAX_SHOW" "$RESULT_FILE" | sed 's/^/ - /' | tr '\n' '; ')
        remain=$((count - MAX_SHOW))
        current_state="SUID/SGID/Sticky 설정 파일 ${count}개 발견: ${shown_list} ... 외 ${remain}개"
    fi
fi

# 결과 분석이 끝난 직후, 변수에 값이 할당되었으므로 즉시 삭제
[ -f "$RESULT_FILE" ] && rm -f "$RESULT_FILE"

# 결과 출력
printf "%s\n%s\n" "$status" "$current_state"