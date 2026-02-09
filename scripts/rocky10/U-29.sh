#!/bin/bash
################################################################################
# KISA 취약점 분석: U-29
# 항목명: hosts.lpd 파일 소유자 및 권한 설정
# 점검 내용: /etc/hosts.lpd 파일의 제거 및 소유자/권한 적절성 점검
# (채점/실습 기준 - 600 고정)
#   양호: /etc/hosts.lpd 파일이 존재하지 않거나, root 소유 + 권한이 정확히 600
#   취약: 파일 존재 시 root 소유가 아니거나, 권한이 600이 아님(예: 400도 취약 처리)
# 위험도: 하
################################################################################
# 출력 규칙:
# 1번째 줄: status (양호|취약|수동 확인 필요|점검 불가)
# 2번째 줄: current_state (요약 문자열)

status="취약"
current_state="/etc/hosts.lpd 점검 실패"
TARGET_FILE="/etc/hosts.lpd"

if [[ ! -f "$TARGET_FILE" ]]; then
  status="양호"
  current_state="$TARGET_FILE 파일이 존재하지 않습니다."
else
  owner="$(stat -c "%U" "$TARGET_FILE" 2>/dev/null)"
  perm="$(stat -c "%a" "$TARGET_FILE" 2>/dev/null)"

  if [[ -z "$owner" || -z "$perm" ]]; then
    status="수동 확인 필요"
    current_state="$TARGET_FILE 소유자/권한 정보를 확인할 수 없습니다."
  else
    reason=()

    if [[ "$owner" != "root" ]]; then
      reason+=("소유자가 root가 아님($owner)")
    fi
    if [[ "$perm" != "600" ]]; then
      reason+=("권한이 600이 아님($perm)")
    fi

    if (( ${#reason[@]} > 0 )); then
      status="취약"
      current_state="$TARGET_FILE 설정 미흡: $(IFS=", "; echo "${reason[*]}")"
    else
      status="양호"
      current_state="$TARGET_FILE 파일이 root 소유이며 권한이 600으로 설정되어 있습니다."
    fi
  fi
fi

printf "%s\n%s\n" "$status" "$current_state"
