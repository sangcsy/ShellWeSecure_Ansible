#!/bin/bash

################################################################################
# KISA 취약점 분석: U-26 (Rocky 9)
# 항목명: /dev에 존재하지 않는 device 파일 점검
# 점검 내용: 허용할 호스트에 대한 접속 IP주소 제한 및 포트 제한 설정 여부 점검
# 판단 기준:
#   양호: /dev 디렉터리에 대한 파일 점검 후 존재하지 않는 device 파일을 제거한 경우
#   취약: /dev 디렉터리에 대한 파일 미점검 또는 존재하지 않는 device 파일을 방치한 경우
# 위험도: 상
################################################################################


# 결과 변수 초기화
STATUS="양호"
CURRENT_STATE="/dev 디렉터리에 존재하지 않는 device 파일이 없음"

# 1. /dev 디렉터리 내 일반 파일(-type f) 검색
# /dev 내에 존재해야 할 파일은 주로 block(b) 또는 character(c) 장치 파일임
# 일반 파일이 존재할 경우 침해사고의 흔적이나 비정상적인 설정일 가능성이 큼
FIND_RESULTS=$(find /dev -type f 2>/dev/null)

# 2. 결과 분석
if [ -n "$FIND_RESULTS" ]; then
    FIND_COUNT=$(echo "$FIND_RESULTS" | wc -l)
else
    FIND_COUNT=0
fi

if [ "$FIND_COUNT" -gt 0 ]; then
    STATUS="취약"
    # 발견된 첫 번째 일반 파일명을 샘플로 추출
    SAMPLE_FILE=$(echo "$FIND_RESULTS" | head -n 1)
    
    if [ "$FIND_COUNT" -gt 1 ]; then
        CURRENT_STATE="/dev 내 일반 파일 ${FIND_COUNT}개 발견 (${SAMPLE_FILE} 등...)"
    else
        CURRENT_STATE="/dev 내 일반 파일 ${FIND_COUNT}개 발견 (${SAMPLE_FILE})"
    fi
else
    STATUS="양호"
    CURRENT_STATE="/dev 디렉터리에 존재하지 않는 device 파일이 없음"
fi

# -----------------------------
# 3. 최종 출력 (Ansible 파싱용)
# -----------------------------
printf "%s\n%s\n" "$STATUS" "$CURRENT_STATE"