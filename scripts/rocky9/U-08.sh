#!/bin/bash

################################################################################
# KISA 취약점 분석: U-08
# 항목명: 관리자 그룹에 최소한의 계정 포함 (확장: /etc/passwd 기본그룹 GID=0 포함)
#
# [KISA 가이드 기준]
# 점검 내용: 시스템 관리자 그룹(root)에 최소한(root 및 시스템 관리 허용 계정)만 존재 여부 점검
# 판단 기준:
#   양호 : 관리자 그룹에 불필요한 계정이 등록되어 있지 않은 경우
#   취약 : 관리자 그룹에 불필요한 계정이 등록된 경우
# 점검/조치 예:
#   Step 1) /etc/group 파일에 root 그룹에 포함된 계정 확인
#   Step 2) 불필요한 계정을 그룹원에서 제거 (gpasswd -d <user> root)
#
# [운영 보완(가이드 외 팁)]
# - /etc/group(보조 그룹)뿐 아니라 /etc/passwd의 기본 그룹(GID)도 권한에 영향을 줌
# - GID=0(=root 그룹)을 기본 그룹으로 가진 계정은 /etc/group 멤버 리스트에 나타나지 않을 수 있음
# - 따라서 아래 스크립트는:
#   1) /etc/group의 root 그룹 4번째 필드 멤버
#   2) /etc/passwd에서 기본 그룹(GID)=0 인 계정(root 제외)
#   을 모두 수집해 최소 계정 원칙 위반 후보로 리포팅
#
# 판정(자동화 안전모드):
#   - root 그룹 권한 후보(root 외)가 하나라도 있으면: "수동 확인 필요"
#     (불필요 여부는 운영 정책 판단이 필요하므로 자동으로 취약 단정하지 않음)
#   - 후보가 없으면: "양호"
################################################################################

# 출력 규칙:
# 1번째 줄: STATUS (양호|취약|수동 확인 필요|점검 불가)
# 2번째 줄: CURRENT_STATE (요약 문자열)

status="수동 확인 필요"
current_state="관리자 그룹(root) 멤버 점검"

GROUP_FILE="/etc/group"
PASSWD_FILE="/etc/passwd"

# root 권한(실행 방식 통일)
if [[ $EUID -ne 0 ]]; then
  status="점검 불가"
  current_state="root 권한 필요(sudo로 실행)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

if [[ ! -f "$GROUP_FILE" ]]; then
  status="수동 확인 필요"
  current_state="/etc/group 파일이 존재하지 않음"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

if [[ ! -f "$PASSWD_FILE" ]]; then
  status="수동 확인 필요"
  current_state="/etc/passwd 파일이 존재하지 않음"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# root 그룹 존재 확인
if ! awk -F: '$1=="root"{found=1} END{exit(found?0:1)}' "$GROUP_FILE" 2>/dev/null; then
  status="수동 확인 필요"
  current_state="root 그룹이 /etc/group에 존재하지 않음(환경/포맷 확인 필요)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# --- 1) /etc/group의 root 그룹 보조 멤버 수집 ---
root_members="$(awk -F: '$1=="root"{print $4; exit}' "$GROUP_FILE" 2>/dev/null | tr -d ' ')"

EXTRA=()

if [[ -n "$root_members" ]]; then
  IFS=',' read -r -a member_arr <<< "$root_members"
  for u in "${member_arr[@]}"; do
    [[ -z "$u" ]] && continue
    [[ "$u" == "root" ]] && continue
    EXTRA+=("$u(보조그룹)")
  done
fi

# --- 2) /etc/passwd의 기본 그룹(GID)=0 계정 수집(root 제외) ---
# 형식: user:pw:uid:gid:gecos:home:shell
passwd_gid0_members="$(awk -F: '$1!="root" && $4==0 {print $1}' "$PASSWD_FILE" 2>/dev/null)"

if [[ -n "$passwd_gid0_members" ]]; then
  while IFS= read -r u; do
    [[ -z "$u" ]] && continue
    EXTRA+=("$u(기본그룹0)")
  done <<< "$passwd_gid0_members"
fi

# 중복 제거(같은 계정이 보조그룹/기본그룹 모두로 잡힐 수 있음)
# Bash 4+ associative array 사용
declare -A seen
DEDUP=()
for item in "${EXTRA[@]}"; do
  # item은 "user(tag)" 형태 -> user를 키로 사용
  key="${item%%(*}"
  if [[ -z "${seen[$key]}" ]]; then
    seen[$key]=1
    DEDUP+=("$item")
  else
    # 이미 같은 user가 있으면 tag만 합쳐서 표현하고 싶다면 여기서 확장 가능
    :
  fi
done

# 판정(가이드 취지 + 오탐 방지)
if [[ ${#DEDUP[@]} -eq 0 ]]; then
  status="양호"
  current_state="root 그룹 권한 보유 계정(root 외) 없음(/etc/group 멤버·/etc/passwd GID=0 모두 해당 없음)"
else
  status="수동 확인 필요"
  list=$(IFS=', '; echo "${DEDUP[*]}")
  current_state="root 그룹 권한 보유 후보(root 외) 존재: ${list} (업무 필요성 확인 후 불필요 계정 제거 권고)"
fi

printf "%s\n%s\n" "$status" "$current_state"
exit 0