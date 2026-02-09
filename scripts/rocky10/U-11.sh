#!/bin/bash

################################################################################
# KISA 취약점 분석: U-11
# 항목명: 사용자 shell 점검
# 점검 내용: 로그인이 불필요한 계정(가이드 목록)에 /bin/false 또는 /sbin/nologin 쉘 부여 여부 점검
# 판단 기준:
#   양호 : 로그인이 필요하지 않은 계정에 /bin/false(/sbin/nologin) 쉘이 부여된 경우
#   취약 : 로그인이 필요하지 않은 계정에 /bin/false(/sbin/nologin) 쉘이 부여되지 않은 경우
# 점검 대상: /etc/passwd
# 위험도: 하
################################################################################

# 출력 규칙:
# 1번째 줄: STATUS (양호|취약|수동 확인 필요|점검 불가)
# 2번째 줄: CURRENT_STATE (요약 문자열)

status="양호"
current_state="사용자 shell 점검"

PASSWD_FILE="/etc/passwd"


if [[ ! -f "$PASSWD_FILE" ]]; then
  status="점검 불가"
  current_state="/etc/passwd 파일이 존재하지 않음"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# 가이드에 명시된 "로그인이 불필요한 계정" 목록
# (가이드 예시 grep: ^daemon|^bin|^sys|^adm|^listen|^nobody|^nobody4|^noaccess|^diag|^operator|^games|^gopher
#  문서 오타: deamon -> daemon)
NOLOGIN_ACCOUNTS=(
  daemon bin sys adm listen nobody nobody4 noaccess diag operator games gopher
)

# 가이드 기준 허용 쉘: /bin/false 또는 /sbin/nologin (계열 경로 포함)
is_allowed_nologin_shell() {
  case "$1" in
    "/bin/false"|"/usr/bin/false"|"/sbin/nologin"|"/usr/sbin/nologin") return 0 ;;
    *) return 1 ;;
  esac
}

IMPROPER=()
CHECKED=0
FOUND_TARGET=0

# /etc/passwd 분석: username:passwd:uid:gid:gecos:home:shell
while IFS=':' read -r user _ _ _ _ _ shell; do
  [[ -z "$user" ]] && continue

  # 가이드 예시: grep -v admin (admin 계정은 제외)
  [[ "$user" == "admin" ]] && continue

  # 대상 계정만 점검
  for a in "${NOLOGIN_ACCOUNTS[@]}"; do
    if [[ "$user" == "$a" ]]; then
      FOUND_TARGET=1
      ((CHECKED++))

      # 쉘 공백 제거
      shell="$(echo "$shell" | tr -d '[:space:]')"

      if ! is_allowed_nologin_shell "$shell"; then
        IMPROPER+=("${user}(shell=${shell:-미설정})")
      fi
      break
    fi
  done
done < "$PASSWD_FILE"

# 최종 판정 (가이드대로: 대상 계정에 허용 쉘이 아니면 취약)
if [[ $FOUND_TARGET -eq 0 ]]; then
  status="수동 확인 필요"
  current_state="가이드 대상 계정(daemon/bin/sys/adm/listen/nobody/...)이 /etc/passwd에서 확인되지 않음(환경별 상이)"
elif [[ ${#IMPROPER[@]} -gt 0 ]]; then
  status="취약"
  list=$(IFS=', '; echo "${IMPROPER[*]}")
  current_state="로그인 불필요 계정에 /bin/false(/sbin/nologin) 미설정: ${list}"
else
  status="양호"
  current_state="로그인 불필요 계정(${CHECKED}개)에 /bin/false 또는 /sbin/nologin 설정됨"
fi

printf "%s\n%s\n" "$status" "$current_state"
