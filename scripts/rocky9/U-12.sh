#!/bin/bash

################################################################################
# KISA 취약점 분석: U-12
# 항목명: 세션 종료 시간 설정
# 점검 내용: 사용자 쉘 환경설정 파일에서 Session Timeout 설정 여부 점검
# 판단 기준:
#   양호 : Session Timeout이 600초(10분) 이하로 설정된 경우
#   취약 : Session Timeout이 600초(10분) 이하로 설정되지 않은 경우
# 점검/조치 사례(가이드):
#   [sh, ksh, bash] /etc/profile 파일 내 TMOUT=600 ; export TMOUT
#   [csh] /etc/csh.cshrc 또는 /etc/csh.login 파일 내 set autologout=10
# 위험도: 하
################################################################################

# 출력 규칙:
# 1번째 줄: STATUS (양호|취약|수동 확인 필요|점검 불가)
# 2번째 줄: CURRENT_STATE (요약 문자열)

status="양호"
current_state="Session Timeout(TMOUT/autologout) 점검"

SH_KSH_BASH_FILES=(
  "/etc/profile"
)

CSH_FILES=(
  "/etc/csh.cshrc"
  "/etc/csh.login"
)

PROFILE_D_DIR="/etc/profile.d"

FOUND=0
BAD=()
GOOD=()

is_int() { [[ "$1" =~ ^[0-9]+$ ]]; }

# TMOUT: 주석 제외, 파일 내 "마지막으로 설정된 TMOUT"을 채택
extract_last_tmout() {
  local f="$1"
  awk '
    /^[[:space:]]*#/ { next }
    {
      if ($0 ~ /(^|[[:space:]])(export[[:space:]]+)?TMOUT[[:space:]]*=[[:space:]]*[0-9]+([[:space:]]|;|$)/) {
        match($0, /TMOUT[[:space:]]*=[[:space:]]*[0-9]+/)
        s = substr($0, RSTART, RLENGTH)
        gsub(/[^0-9]/, "", s)
        last = s
      }
    }
    END { if (last != "") print last }
  ' "$f" 2>/dev/null
}

# autologout(csh): 주석 제외, 마지막 설정값(분 단위)
extract_last_autologout() {
  local f="$1"
  awk '
    /^[[:space:]]*#/ { next }
    {
      if ($0 ~ /^[[:space:]]*set[[:space:]]+autologout[[:space:]]*=[[:space:]]*[0-9]+([[:space:]]|$)/) {
        match($0, /autologout[[:space:]]*=[[:space:]]*[0-9]+/)
        s = substr($0, RSTART, RLENGTH)
        gsub(/[^0-9]/, "", s)
        last = s
      }
    }
    END { if (last != "") print last }
  ' "$f" 2>/dev/null
}

# 1) sh/ksh/bash: /etc/profile
for f in "${SH_KSH_BASH_FILES[@]}"; do
  if [[ -f "$f" ]]; then
    v="$(extract_last_tmout "$f")"
    if [[ -n "$v" ]]; then
      FOUND=1
      if is_int "$v" && [[ "$v" -gt 0 && "$v" -le 600 ]]; then
        GOOD+=("TMOUT=${v}(${f})")
      else
        BAD+=("TMOUT=${v}(${f})")
      fi
    fi
  fi
done

# 1-1) /etc/profile.d/*.sh (운영환경에서 /etc/profile이 로딩하는 경우가 많음)
if [[ -d "$PROFILE_D_DIR" ]]; then
  for f in "$PROFILE_D_DIR"/*.sh; do
    [[ -f "$f" ]] || continue
    v="$(extract_last_tmout "$f")"
    if [[ -n "$v" ]]; then
      FOUND=1
      if is_int "$v" && [[ "$v" -gt 0 && "$v" -le 600 ]]; then
        GOOD+=("TMOUT=${v}(${f})")
      else
        BAD+=("TMOUT=${v}(${f})")
      fi
    fi
  done
fi

# 2) csh: autologout <= 10분
for f in "${CSH_FILES[@]}"; do
  if [[ -f "$f" ]]; then
    v="$(extract_last_autologout "$f")"
    if [[ -n "$v" ]]; then
      FOUND=1
      if is_int "$v" && [[ "$v" -gt 0 && "$v" -le 10 ]]; then
        GOOD+=("autologout=${v}min(${f})")
      else
        BAD+=("autologout=${v}min(${f})")
      fi
    fi
  fi
done

# 3) 최종 판정
if [[ "$FOUND" -eq 0 ]]; then
  status="취약"
  current_state="Session Timeout 미설정(TMOUT/autologout 미검출). /etc/profile에 TMOUT=600; export TMOUT 권고"
elif [[ ${#BAD[@]} -gt 0 ]]; then
  status="취약"
  bad_text=$(IFS=', '; echo "${BAD[*]}")
  if [[ ${#GOOD[@]} -gt 0 ]]; then
    good_text=$(IFS=', '; echo "${GOOD[*]}")
    current_state="Session Timeout 기준 미충족: ${bad_text} (참고: ${good_text})"
  else
    current_state="Session Timeout 기준 미충족: ${bad_text}"
  fi
else
  status="양호"
  good_text=$(IFS=', '; echo "${GOOD[*]}")
  current_state="Session Timeout 600초(10분) 이하 설정 확인: ${good_text}"
fi

printf "%s\n%s\n" "$status" "$current_state"
