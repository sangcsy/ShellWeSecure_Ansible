#!/bin/bash
################################################################################
# U-63: sudo 명령어 접근 관리 (Rocky9/Rocky10/Ubuntu24 공통)
# 점검 내용:
#   - /etc/sudoers 파일 소유자/권한 점검
#   - /etc/sudoers.d 디렉토리 자체는 점검 제외
#   - /etc/sudoers.d 내부 "파일만" 점검(README/임시/숨김 제외)
#
# 판단 기준(요청 반영: 640 이하):
#   양호: 소유자 root, 권한 640 이하
#   취약: 소유자 root 아님 또는 권한이 640 초과
#   점검 불가: 필수 파일(/etc/sudoers) 없거나 stat 실패 등
#
# 출력(2줄):
#   1) STATUS (양호|취약|수동 확인 필요|점검 불가)
#   2) CURRENT_STATE
################################################################################

status="양호"
current_state=""
reasons=()
checked_files=0
vuln_count=0

SUDOERS="/etc/sudoers"
SUDOERS_D="/etc/sudoers.d"

# 권한이 "640 이하"인지 판정 (특수권한=0, user<=6, group<=4, other==0)
is_perm_le_640() {
  local perm4="$1"
  local s="${perm4:0:1}"
  local u="${perm4:1:1}"
  local g="${perm4:2:1}"
  local o="${perm4:3:1}"

  # 특수권한 없어야 함
  [[ "$s" != "0" ]] && return 1

  # user: 0~6 허용(7은 x)
  (( u <= 6 )) || return 1

  # group: 0~4 허용(5~7은 x)
  (( g <= 4 )) || return 1

  # other: 반드시 0
  [[ "$o" == "0" ]] || return 1

  return 0
}

check_one_file() {
  local f="$1"

  local owner perm perm4
  owner="$(stat -c '%U' "$f" 2>/dev/null)"
  perm="$(stat -c '%a' "$f" 2>/dev/null)"

  if [[ -z "$owner" || -z "$perm" ]]; then
    status="점검 불가"
    reasons+=("$f: stat 실패(메타정보 확인 불가)")
    return 0
  fi

  perm4="$(printf "%04d" "$perm")"

  local violated=()
  [[ "$owner" != "root" ]] && violated+=("owner=${owner}")

  if ! is_perm_le_640 "$perm4"; then
    violated+=("perm=${perm4}(>640)")
  fi

  if (( ${#violated[@]} > 0 )); then
    status="취약"
    ((vuln_count++))
    reasons+=("$f: $(IFS=', '; echo "${violated[*]}")")
  fi
}

# 1) /etc/sudoers 필수
if [[ ! -f "$SUDOERS" ]]; then
  status="점검 불가"
  current_state="/etc/sudoers 파일 없음"
else
  ((checked_files++))
  check_one_file "$SUDOERS"

  # 2) sudoers.d 내부 파일만 점검 (디렉토리 자체 제외)
  if [[ -d "$SUDOERS_D" ]]; then
    shopt -s nullglob
    for f in "$SUDOERS_D"/*; do
      [[ ! -f "$f" ]] && continue
      base="$(basename "$f")"
      [[ "$base" == "README" ]] && continue
      [[ "$base" =~ \.swp$ ]] && continue
      [[ "$base" =~ ~$ ]] && continue
      [[ "$base" =~ ^\. ]] && continue

      ((checked_files++))
      check_one_file "$f"
    done
    shopt -u nullglob
  fi
fi

# 최종 상태 문자열 구성
if [[ "$status" == "양호" ]]; then
  current_state="sudoers 권한 양호(기준: owner=root, perm 640 이하) - 점검대상 ${checked_files}개"
elif [[ "$status" == "취약" ]]; then
  current_state="취약 설정 발견(총 ${vuln_count}개): $(IFS='; '; echo "${reasons[*]}")"
else
  # 점검 불가
  if (( ${#reasons[@]} > 0 )); then
    current_state="$(IFS='; '; echo "${reasons[*]}")"
  fi
fi

# 결과 출력
printf "%s\n%s\n" "$status" "$current_state"
exit 0
