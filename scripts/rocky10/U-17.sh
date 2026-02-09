#!/bin/bash

################################################################################
# KISA 취약점 분석: U-17
# 항목명: 시스템 시작 스크립트 권한 설정
# 점검 내용: 시스템 시작 스크립트 파일 권한 적절성 여부 점검
# 판단 기준:
#   양호: 시스템 시작 스크립트 파일의 소유자가 root이고, 일반 사용자의 쓰기 권한이 제거된 경우
#   취약: 시스템 시작 스크립트 파일의 소유자가 root가 아니거나, 일반 사용자의 쓰기 권한이 부여된 경우
# 위험도: 상
################################################################################

status="양호"
current_state="시스템 시작 관련 파일 권한 양호"

targets=(
  /etc/systemd/system
  /usr/lib/systemd/system
  /lib/systemd/system
  /etc/init.d
  /etc/rc.d
  /etc/rc.local
)

# 위반 샘플 1건이라도 나오면 취약 처리하고 종료
for t in "${targets[@]}"; do
  if [[ -d "$t" ]]; then
    while IFS= read -r f; do
      # symlink 포함, 대상 파일 기준으로 stat
      owner="$(stat -c '%U' "$f" 2>/dev/null)"
      perm_raw="$(stat -c '%a' "$f" 2>/dev/null)"

      # stat 실패 시 점검 불가
      if [[ -z "$owner" || -z "$perm_raw" ]]; then
        status="점검 불가"
        current_state="파일 정보 확인 실패(stat): ${f}"
        printf "%s\n%s\n" "$status" "$current_state"
        exit 0
      fi

      perm="$(printf "%04d" "$perm_raw")"
      g_perm="${perm:2:1}"
      o_perm="${perm:3:1}"

      # 소유자 root 아니면 취약
      if [[ "$owner" != "root" ]]; then
        status="취약"
        current_state="소유자 위반: ${f}(owner=${owner}, perm=${perm})"
        printf "%s\n%s\n" "$status" "$current_state"
        exit 0
      fi

      # group/other write 있으면 취약
      if (( (g_perm & 2) == 2 || (o_perm & 2) == 2 )); then
        status="취약"
        current_state="권한 위반(group/other write): ${f}(owner=${owner}, perm=${perm})"
        printf "%s\n%s\n" "$status" "$current_state"
        exit 0
      fi

    done < <(
      find "$t" -type f \
        ! -path "*/.wants/*" \
        ! -path "*/.requires/*" \
        2>/dev/null
    )

  elif [[ -f "$t" && ! -L "$t" ]]; then
    owner="$(stat -c '%U' "$t" 2>/dev/null)"
    perm_raw="$(stat -c '%a' "$t" 2>/dev/null)"

    if [[ -z "$owner" || -z "$perm_raw" ]]; then
      status="점검 불가"
      current_state="파일 정보 확인 실패(stat): ${t}"
      printf "%s\n%s\n" "$status" "$current_state"
      exit 0
    fi

    perm="$(printf "%04d" "$perm_raw")"
    g_perm="${perm:2:1}"
    o_perm="${perm:3:1}"

    if [[ "$owner" != "root" ]]; then
      status="취약"
      current_state="소유자 위반: ${t}(owner=${owner}, perm=${perm})"
      printf "%s\n%s\n" "$status" "$current_state"
      exit 0
    fi

    if (( (g_perm & 2) == 2 || (o_perm & 2) == 2 )); then
      status="취약"
      current_state="권한 위반(group/other write): ${t}(owner=${owner}, perm=${perm})"
      printf "%s\n%s\n" "$status" "$current_state"
      exit 0
    fi
  fi
done

printf "%s\n%s\n" "$status" "$current_state"