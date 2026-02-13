#!/bin/bash

################################################################################
# KISA 취약점 분석: U-55 (Rocky 9)
# 항목명: FTP 계정 shell 제한
# 점검 내용: FTP(또는 FTP 용도로 사용되는) 계정에 로그인 가능한 쉘 설정 여부 점검
# 판단 기준:
#   양호: 점검 대상 계정이 존재하지 않거나, 존재 시 /bin/false(/sbin/nologin) 등 제한 쉘인 경우
#   취약: 점검 대상 계정에 로그인 가능한 쉘이 부여되어 있는 경우
# 위험도: 중
#
# 치명적 개선 포인트:
# - /etc/passwd 직접 파싱 대신 getent 사용(NSS/LDAP/NIS 반영)
# - 'ftp' 단일 계정이 아니라 FTP 용도로 흔히 쓰는 계정 후보도 함께 점검
################################################################################

# 출력 규칙:
# 1번째 줄: STATUS (양호|취약|수동 확인 필요|점검 불가)
# 2번째 줄: CURRENT_STATE (요약 문자열)

status="양호"
current_state="점검 대상 FTP 계정들에서 로그인 가능한 쉘 미발견"

# 점검 대상 계정 후보(현장 빈도 높은 값 포함)
# - ftp: 전통적 기본 계정
# - vsftpd/proftpd/pure-ftpd: 서비스 계정으로 운영되는 경우
# - ftpuser/ftptest: 운영자가 만든 FTP 전용 로컬 계정으로 흔함
target_users=("ftp" "ftpuser" "ftptest" "vsftpd" "proftpd" "pureftpd" "anonymous")

# 제한 쉘(허용되는 값)
restricted_shells=("/sbin/nologin" "/usr/sbin/nologin" "/bin/false" "/usr/bin/false")

# 취약 계정 리스트/상태 누적
vuln_found=0
vuln_list=()
checked_list=()
notfound_list=()

# /etc/shells 파일 존재 여부 (로그인 가능한 쉘 판정 보조)
shells_file="/etc/shells"
shells_file_ok=0
[[ -r "$shells_file" ]] && shells_file_ok=1

# 안전하게: getent 사용 (NSS 전체 반영)
if ! command -v getent >/dev/null 2>&1; then
  status="점검 불가"
  current_state="getent 명령어 없음(NSS 기반 계정 조회 불가)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

is_restricted_shell() {
  local sh="$1"
  for r in "${restricted_shells[@]}"; do
    [[ "$sh" == "$r" ]] && return 0
  done
  return 1
}

is_listed_in_etc_shells() {
  local sh="$1"
  [[ $shells_file_ok -ne 1 ]] && return 2  # unknown
  grep -qxF "$sh" "$shells_file" && return 0 || return 1
}

for u in "${target_users[@]}"; do
  # getent passwd <user> 결과: name:pw:uid:gid:gecos:home:shell
  entry="$(getent passwd "$u" 2>/dev/null || true)"
  if [[ -z "$entry" ]]; then
    notfound_list+=("$u")
    continue
  fi

  checked_list+=("$u")

  user_shell="$(printf "%s" "$entry" | awk -F: '{print $7}')"
  [[ -z "$user_shell" ]] && user_shell="(empty)"

  # 1) 제한 쉘이면 양호로 간주
  if is_restricted_shell "$user_shell"; then
    continue
  fi

  # 2) 제한 쉘이 아니면: /etc/shells에 등록된 "로그인 쉘"인지 확인
  # - /etc/shells에 있으면 로그인 가능 쉘로 취급될 여지가 큼 → 취약
  # - /etc/shells를 못 읽으면 보수적으로 취약 처리(치명 누락 방지)
  is_listed_in_etc_shells "$user_shell"
  rc=$?

  if [[ $rc -eq 0 ]]; then
    vuln_found=1
    vuln_list+=("${u}(${user_shell})")
  elif [[ $rc -eq 2 ]]; then
    # /etc/shells 확인 불가: 보수적으로 취약 처리
    vuln_found=1
    vuln_list+=("${u}(${user_shell}; /etc/shells 확인불가)")
  else
    # /etc/shells에 없더라도, 쉘 경로 자체가 제한 쉘이 아니면
    # 환경/서비스 설정에 따라 접근 가능성이 남으므로 보수적으로 취약 처리
    vuln_found=1
    vuln_list+=("${u}(${user_shell})")
  fi
done

if [[ $vuln_found -eq 1 ]]; then
  status="취약"
  current_state="로그인 가능한 쉘이 부여된 FTP 관련 계정 발견: ${vuln_list[*]}"
else
  # 점검 대상 계정이 하나도 없으면 양호로 명확히 출력
  if [[ ${#checked_list[@]} -eq 0 ]]; then
    status="양호"
    current_state="점검 대상 FTP 관련 계정 미존재: ${target_users[*]}"
  else
    status="양호"
    current_state="점검 대상 계정(존재): ${checked_list[*]} / 모두 제한 쉘 적용"
  fi
fi

printf "%s\n%s\n" "$status" "$current_state"
