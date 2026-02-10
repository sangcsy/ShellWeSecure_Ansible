#!/bin/bash

################################################################################
# KISA 취약점 분석: U-04
# 항목명: 비밀번호 파일 보호
# 점검 내용: /etc/passwd의 2번째 필드가 'x'인지(Shadow 사용) 점검
# 판단 기준(KISA):
#   양호: 쉐도우 비밀번호를 사용하거나, 비밀번호를 암호화하여 저장하는 경우
#   취약: 쉐도우 비밀번호를 사용하지 않고, 비밀번호를 암호화하여 저장하지 않는 경우
# (SOLARIS/LINUX 예시)
#   /etc/passwd 두 번째 필드가 x 인지 확인
################################################################################

# 출력 규칙:
# 1번째 줄: STATUS (양호|취약|수동 확인 필요|점검 불가)
# 2번째 줄: CURRENT_STATE (요약 문자열)

status="수동 확인 필요"
current_state="비밀번호 파일 보호 상태 확인"

PASSWD_FILE="/etc/passwd"
SHADOW_FILE="/etc/shadow"

# root 권한 필요(정책상 sudo 실행 전제)
if [[ $EUID -ne 0 ]]; then
  status="점검 불가"
  current_state="root 권한 필요(sudo로 실행)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# 1) /etc/passwd 존재 확인
if [[ ! -f "$PASSWD_FILE" ]]; then
  status="수동 확인 필요"
  current_state="/etc/passwd 파일이 존재하지 않음"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# 2) /etc/shadow 존재 확인 (Linux 기준, 없으면 shadow 미사용 가능성 높음)
if [[ ! -f "$SHADOW_FILE" ]]; then
  status="취약"
  current_state="/etc/shadow 파일이 존재하지 않음(Shadow 비밀번호 미사용 가능)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# 3) /etc/passwd 두 번째 필드 점검 (root 포함 전체 계정)
# - 가이드 예시는 'x' 확인이 핵심
# - 해시/문자열이 들어있으면 passwd에 비밀번호 저장(취약)
# - '*', '!' 등은 잠금 의미로 환경에 따라 다르므로 수동 확인 필요로 분리(오탐 방지)
VULN_USERS=()
CHECK_USERS=()

while IFS=':' read -r user pass _; do
  [[ -z "$user" ]] && continue

  case "$pass" in
    x|X)
      : # 가이드 예시 기준: 정상(Shadow 사용)
      ;;
    "" )
      # 빈 값: 패스워드 없음(로그인 가능/불가가 설정에 따라 다름)
      CHECK_USERS+=("${user}(빈값)")
      ;;
    "!"|"!!"|"*" )
      # 잠금: passwd에 해시/평문 저장은 아니지만, 'shadow 사용' 증거도 아님 -> 수동확인
      CHECK_USERS+=("${user}(${pass})")
      ;;
    *)
      # 해시/평문/그 외 문자열이 passwd에 직접 존재 -> 취약
      VULN_USERS+=("${user}(${pass})")
      ;;
  esac
done < "$PASSWD_FILE"

if [[ ${#VULN_USERS[@]} -gt 0 ]]; then
  status="취약"
  issue_list=$(IFS=', '; echo "${VULN_USERS[*]}")
  current_state="/etc/passwd 두 번째 필드에 x 외 값 존재(비밀번호 직접 저장 가능): ${issue_list}"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

if [[ ${#CHECK_USERS[@]} -gt 0 ]]; then
  status="수동 확인 필요"
  check_list=$(IFS=', '; echo "${CHECK_USERS[*]}")
  current_state="passwd 2번째 필드가 x가 아닌 잠금/빈값 계정 존재(정책 확인 필요): ${check_list}"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# 여기까지 왔으면 모든 계정이 x/X 이고 shadow 파일도 존재
status="양호"
passwd_perm="$(stat -c '%a' "$PASSWD_FILE" 2>/dev/null || echo "unknown")"
shadow_perm="$(stat -c '%a' "$SHADOW_FILE" 2>/dev/null || echo "unknown")"
current_state="Shadow 비밀번호 사용(passwd 2번째 필드=x, passwd_perm=${passwd_perm}, shadow_perm=${shadow_perm})"
printf "%s\n%s\n" "$status" "$current_state"
exit 0