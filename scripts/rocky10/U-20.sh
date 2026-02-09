#!/bin/bash

################################################################################
# KISA 취약점 분석: U-20
# 항목명: /etc/(x)inetd.conf 파일 소유자 및 권한 설정
# 점검 내용: /etc/(x)inetd.conf 파일 권한 적절성 여부 점검
# 판단 기준:
#   양호: /etc/(x)inetd.conf 파일의 소유자가 root이고, 권한이 600 이하인 경우
#   취약: /etc/(x)inetd.conf 파일의 소유자가 root가 아니거나, 권한이 600 이하가 아닌 경우
# 위험도: 상
################################################################################

status="양호"
current_state="inetd/xinetd 설정 파일 권한 양호"

inetd="/etc/inetd.conf"
xinetd="/etc/xinetd.conf"

# 둘 다 없으면 수동 확인 필요(미사용/미설치 확인)
if [[ ! -e "$inetd" && ! -e "$xinetd" ]]; then
  status="수동 확인 필요"
  current_state="inetd/xinetd 설정 파일 없음(미설치/미사용 여부 확인 필요)"
else
  reasons=()
  ok_msgs=()

  for f in "$inetd" "$xinetd"; do
    [[ -e "$f" ]] || continue

    owner="$(stat -c '%U' "$f" 2>/dev/null)"
    perm_raw="$(stat -c '%a' "$f" 2>/dev/null)"

    # stat 실패는 점검 불가로 분리
    if [[ -z "$owner" || -z "$perm_raw" ]]; then
      status="점검 불가"
      current_state="stat 실패(${f} 메타정보 확인 불가: 권한/파일 상태 확인 필요)"
      break
    fi

    perm="$(printf "%04d" "$perm_raw")"
    s_perm="${perm:0:1}"   # 특수권한
    u_perm="${perm:1:1}"   # user
    g_perm="${perm:2:1}"   # group
    o_perm="${perm:3:1}"   # other

    file_reasons=()

    # 소유자 root 체크
    [[ "$owner" != "root" ]] && file_reasons+=("소유자 위반(owner=${owner})")

    # 권한 600 이하(의미 비교)
    # - 특수권한 없어야 함
    [[ "$s_perm" != "0" ]] && file_reasons+=("특수권한 존재(${s_perm})")
    # - user: 6(rw-) 또는 4(r--) 또는 0(---) 허용
    [[ "$u_perm" != "6" && "$u_perm" != "4" && "$u_perm" != "0" ]] && file_reasons+=("user 권한 부적절(${u_perm})")
    # - group/other: 반드시 0(---)
    [[ "$g_perm" != "0" ]] && file_reasons+=("group 권한 부적절(${g_perm})")
    [[ "$o_perm" != "0" ]] && file_reasons+=("other 권한 부적절(${o_perm})")

    if (( ${#file_reasons[@]} > 0 )); then
      reasons+=("${f}: $(IFS=', '; echo "${file_reasons[*]}") (perm=${perm})")
    else
      ok_msgs+=("${f}: owner=root, perm=${perm}")
    fi
  done

  # 최종 판정(출력은 항상 마지막)
  if [[ "$status" != "점검 불가" ]]; then
    if (( ${#reasons[@]} > 0 )); then
      status="취약"
      current_state="$(IFS='; '; echo "${reasons[*]}")"
    else
      status="양호"
      if (( ${#ok_msgs[@]} > 0 )); then
        current_state="권한 적절(기준: 600 이하): $(IFS='; '; echo "${ok_msgs[*]}")"
      else
        # 이론상 여기 오기 어렵지만 안전하게 처리
        status="수동 확인 필요"
        current_state="대상 파일 확인 불가(파일 존재/상태 확인 필요)"
      fi
    fi
  fi
fi

printf "%s\n%s\n" "$status" "$current_state"