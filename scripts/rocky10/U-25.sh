#!/bin/bash

################################################################################
# KISA 취약점 분석: U-25 (Rocky 9)
# 항목명: world writable 파일 점검
# 점검 내용: 불필요한 world writable 파일 여부 점검
# 판단 기준:
#   양호: world writable 파일이 존재하지 않거나, 존재 시 설정 이유를 인지하고 있는 경우
#   취약: world writable 파일이 존재하나 설정 이유를 인지하지 못하고 있는 경우
# 위험도: 상
################################################################################

# 결과 변수 초기화
STATUS="양호"
CURRENT_STATE="World Writable 파일이 존재하지 않음"

# 제외할 디렉터리 정의
EXCLUDE_DIRS=("/proc" "/sys" "/dev" "/run" "/var/lib/docker" "/var/lib/containerd")

# 1. 가이드라인 기반 상세 검색 수행
# 연산자 우선순위를 위해 \( \)를 사용하여 제외 디렉터리를 먼저 처리
FIND_EXCLUDE=""
for dir in "${EXCLUDE_DIRS[@]}"; do
    if [ -z "$FIND_EXCLUDE" ]; then
        FIND_EXCLUDE="-path $dir"
    else
        FIND_EXCLUDE="$FIND_EXCLUDE -o -path $dir"
    fi
done

# 파일을 생성하지 않고 변수에 결과 저장 (메모리 처리)
# 결과가 너무 많을 경우를 대비해 변수에 담음
# 파일명 깨짐 방지를 위해 find 결과를 그대로 변수에 저장
FIND_RESULTS=$(find / \( $FIND_EXCLUDE \) -prune -o \
    -xdev -type f -perm -0002 -print 2>/dev/null)

# 2. 결과 분석
if [ -n "$FIND_RESULTS" ]; then
    FIND_COUNT=$(echo "$FIND_RESULTS" | wc -l)
else
    FIND_COUNT=0
fi

if [ "$FIND_COUNT" -gt 0 ]; then
    STATUS="수동 확인 필요"
    # 파일명 파싱 대신 find 결과 그대로 사용
    SAMPLE_FILE=$(echo "$FIND_RESULTS" | head -n 1)

    if [ "$FIND_COUNT" -gt 1 ]; then
        CURRENT_STATE="World Writable 파일 ${FIND_COUNT}개 발견 (${SAMPLE_FILE} 등)"
    else
        CURRENT_STATE="World Writable 파일 ${FIND_COUNT}개 발견 (${SAMPLE_FILE})"
    fi
else
    STATUS="양호"
    CURRENT_STATE="World Writable 파일이 존재하지 않음"
fi

# -----------------------------
# 3. 최종 출력 (Ansible 파싱용)
# -----------------------------
printf "%s\n%s\n" "$STATUS" "$CURRENT_STATE"