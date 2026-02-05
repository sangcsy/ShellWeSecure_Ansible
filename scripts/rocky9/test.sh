#!/bin/bash

# 테스트용 변수 설정
STATUS="양호"
CURRENT_STATE="테스트 스크립트를 정상적으로 수행했습니다."

# 요청하신 출력 포맷 (1줄: 상태, 2줄: 내용)
printf "%s\n%s\n" "$STATUS" "$CURRENT_STATE"