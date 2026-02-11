#!/bin/bash

################################################################################
# KISA 취약점 분석: U-18
# 항목명: /etc/shadow 파일 소유자 및 권한 설정
# 점검 내용: /etc/shadow 파일 권한 적절성 여부 점검
# 판단 기준:
#   양호: /etc/shadow 파일의 소유자가 root이고, 권한이 400 이하인 경우
#   취약: /etc/shadow 파일의 소유자가 root가 아니거나, 권한이 400 이하가 아닌 경우
# 위험도: 상
################################################################################

status="양호"
current_state="/etc/shadow 권한 양호"
target="/etc/shadow"

# 파일 없으면 점검 불가
if [[ ! -e "$target" ]]; then
  status="점검 불가"
  current_state="/etc/shadow 파일 미존재"
else
  owner="$(stat -c '%U' "$target" 2>/dev/null)"
  perm_raw="$(stat -c '%a' "$target" 2>/dev/null)"

  # stat 실패는 점검 불가로 분리
  if [[ -z "$owner" || -z "$perm_raw" ]]; then
    status="점검 불가"
    current_state="stat 실패(/etc/shadow 메타정보 확인 불가: 권한/파일 상태 확인 필요)"
  else
    # 4자리로 정규화(특수권한 포함)
    perm="$(printf "%04d" "$perm_raw")"
    s_perm="${perm:0:1}"   # 특수권한
    u_perm="${perm:1:1}"   # user
    g_perm="${perm:2:1}"   # group
    o_perm="${perm:3:1}"   # other

    reasons=()

    # 소유자 root 체크
    [[ "$owner" != "root" ]] && reasons+=("소유자 위반(owner=${owner})")

    # 권한 400 이하(의미 비교)
    # - 특수권한 없어야 함
    [[ "$s_perm" != "0" ]] && reasons+=("특수권한 존재(${s_perm})")
    # - user는 4(r--) 또는 0(---)만 허용 (기준서가 400 이하이므로 write/exec 불가)
    [[ "$u_perm" != "4" && "$u_perm" != "0" ]] && reasons+=("user 권한 부적절(${u_perm})")
    # - group/other는 반드시 0(---)
    [[ "$g_perm" != "0" ]] && reasons+=("group 권한 부적절(${g_perm})")
    [[ "$o_perm" != "0" ]] && reasons+=("other 권한 부적절(${o_perm})")

    if (( ${#reasons[@]} > 0 )); then
      status="취약"
      current_state="/etc/shadow owner=${owner}, perm=${perm} -> $(IFS=', '; echo "${reasons[*]}")"
    else
      status="양호"
      current_state="/etc/shadow owner=root, perm=${perm} (기준: 400 이하)"
    fi
  fi
fi

printf "%s\n%s\n" "$status" "$current_state"