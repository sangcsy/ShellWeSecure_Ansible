#!/bin/bash

################################################################################
# KISA 취약점 분석: U-21
# 항목명: /etc/(r)syslog.conf 파일 소유자 및 권한 설정
# 점검 내용: syslog 관련 설정 파일의 소유자가 root이고 권한이 640 이하인지 점검
# 판단 기준:
#   양호: /etc/(r)syslog.conf 파일의 소유자가 root(또는 bin, sys)이고, 권한이 640 이하인 경우
#   취약: /etc/(r)syslog.conf 파일의 소유자가 root(또는 bin, sys)가 아니거나, 권한이 640 이하가 아닌 경우
# 위험도: 상
################################################################################

status="양호"
current_state=""
vuln_reasons=""          # 취약 상세 내역 (한 줄 누적)
checked_count=0          # 실제 점검한 파일 수

# 점검 대상 환경변수 파일
CHECK_FILES=(
  ".bash_profile"
  ".bashrc"
  ".bash_logout"
  ".profile"
  ".kshrc"
  ".cshrc"
  ".login"  
  ".exrc"
  ".netrc"
)

# /etc/passwd 기반 사용자 순회
while IFS=: read -r username _ uid gid _ home shell; do

  # 로그인 불가능 계정 제외
  if [[ "$shell" == */nologin || "$shell" == */false ]]; then
    continue
  fi

  # 홈 디렉터리 없으면 제외
  [ ! -d "$home" ] && continue

  for file in "${CHECK_FILES[@]}"; do
    target_file="$home/$file"

    if [ -f "$target_file" ]; then
      ((checked_count++))

      f_owner=$(stat -c "%U" "$target_file" 2>/dev/null)
      f_perm=$(stat -c "%a" "$target_file" 2>/dev/null)
      [[ -z "$f_owner" || -z "$f_perm" ]] && continue

      is_vuln=false
      reason=""

      # [1] 소유자 점검
      if [[ "$f_owner" != "root" && "$f_owner" != "$username" ]]; then
        is_vuln=true
        reason+="소유자불일치($f_owner)"
      fi

      # [2] Group / Other 쓰기 권한 점검
      g_perm=${f_perm: -2:1}
      o_perm=${f_perm: -1:1}

      if (( g_perm & 2 )) || (( o_perm & 2 )); then
        is_vuln=true
        [[ -n "$reason" ]] && reason+=","
        reason+="쓰기권한노출($f_perm)"
      fi

      # 취약 누적 (한 줄)
      if [ "$is_vuln" = true ]; then
        status="취약"

        entry="계정=$username 파일=$target_file 원인=$reason"

        if [ -z "$vuln_reasons" ]; then
          vuln_reasons="$entry"
        else
          vuln_reasons="$vuln_reasons ; $entry"
        fi
      fi
    fi
  done

done < /etc/passwd

# 최종 결과 조합
if [ "$checked_count" -eq 0 ]; then
  current_state="점검 대상 환경변수 파일 없음"
elif [ "$status" = "양호" ]; then
  current_state="모든 사용자 환경변수 파일($checked_count개) 소유자 및 권한 양호"
else
  current_state="사용자 환경변수 파일 설정 취약 발견: $vuln_reasons"
fi

# 결과 출력
printf "%s\n%s\n" "$status" "$current_state"