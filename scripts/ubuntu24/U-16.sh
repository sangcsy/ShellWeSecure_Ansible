#!/bin/bash

################################################################################
# KISA 취약점 분석: U-16
# 항목명: /etc/passwd 파일 소유자 및 권한 설정
# 점검 내용: /etc/passwd 파일 권한 적절성 여부 점검
# 판단 기준:
#   양호: /etc/passwd 파일의 소유자가 root이고, 권한이 644 이하인 경우
#   취약: /etc/passwd 파일의 소유자가 root가 아니거나, 권한이 644 이하가 아닌 경우
# 위험도: 상
################################################################################

status="양호"
current_state="/etc/passwd 권한 양호"
target="/etc/passwd"

# 파일 없으면 점검 불가
if [[ ! -e "$target" ]]; then
  status="점검 불가"
  current_state="/etc/passwd 파일 미존재"
else
  owner="$(stat -c '%U' "$target" 2>/dev/null)"
  perm_raw="$(stat -c '%a' "$target" 2>/dev/null)"
  
	# stat 실패 대비
  if [[ -z "$owner" || -z "$perm_raw" ]]; then
    status="점검 불가"
    current_state="stat 실패(/etc/passwd 메타정보 확인 불가: 권한/파일 상태 확인 필요)"
  else
    perm="$(printf "%04d" "$perm_raw")"
    s_perm="${perm:0:1}"   # 특수권한
    u_perm="${perm:1:1}"
    g_perm="${perm:2:1}"
    o_perm="${perm:3:1}"

    reasons=()

    # 소유자 root
    if [[ "$owner" != "root" ]]; then
      reasons+=("소유자 위반(owner=${owner})")
    fi

    # 644 이하(의미 비교)
    # - 특수권한 없어야 함
    [[ "$s_perm" != "0" ]] && reasons+=("특수권한 존재(${s_perm})")
    # - user: 6(rw-) 또는 4(r--)만 허용
    [[ "$u_perm" != "6" && "$u_perm" != "4" ]] && reasons+=("user 권한 부적절(${u_perm})")
    # - group: 4(r--) 또는 0(---)만 허용
    [[ "$g_perm" != "4" && "$g_perm" != "0" ]] && reasons+=("group 권한 부적절(${g_perm})")
    # - other: 4(r--) 또는 0(---)만 허용
    [[ "$o_perm" != "4" && "$o_perm" != "0" ]] && reasons+=("other 권한 부적절(${o_perm})")

    if (( ${#reasons[@]} > 0 )); then
      status="취약"
      current_state="/etc/passwd owner=${owner}, perm=${perm} -> $(IFS=', '; echo "${reasons[*]} (기준: 644 이하)")"
    else
      status="양호"
      current_state="/etc/passwd owner=root, perm=${perm} (기준: 644 이하)"
    fi
  fi
fi

printf "%s\n%s\n" "$status" "$current_state"