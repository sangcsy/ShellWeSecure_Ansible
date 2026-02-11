#!/bin/bash

################################################################################
# KISA 취약점 분석: U-09
# 항목명: 계정이 존재하지 않는 GID 금지
#
# 가이드 요지:
# - /etc/group, /etc/gshadow 파일에 계정이 존재하지 않거나 불필요한 그룹 존재 여부 점검
# - /etc/group 파일과 /etc/passwd 파일을 비교하여 점검하기를 권고
# - 불필요 그룹은 운영 정책에 따라 다를 수 있으므로 제거 전 검토 필요
#
# 운영 보완(오탐 방지):
# - 임계값(예: 3개 초과 취약)은 근거가 약해 정상 서버도 취약으로 뜰 수 있음 → 사용하지 않음
# - 대신 GID 범위로 분류:
#   * GID < 1000 : 시스템 예약 그룹(사용자 없어도 흔함) → 참고용 리포팅
#   * GID >= 1000: 일반 생성 그룹(사용자 없으면 불필요 가능성 높음) → 수동 확인 필요 강조
################################################################################

# 출력 규칙:
# 1번째 줄: STATUS (양호|취약|수동 확인 필요|점검 불가)
# 2번째 줄: CURRENT_STATE (요약 문자열)

GROUP_FILE="/etc/group"
PASSWD_FILE="/etc/passwd"
GSHADOW_FILE="/etc/gshadow"

status="양호"
current_state="고아 그룹 점검"

if [[ ! -f "$GROUP_FILE" || ! -f "$PASSWD_FILE" ]]; then
  printf "수동 확인 필요\n/etc/group 또는 /etc/passwd 파일 없음\n"
  exit 0
fi

# gshadow 존재 여부(가이드 언급)
gshadow_exists=0
if [[ -f "$GSHADOW_FILE" ]]; then
  gshadow_exists=1
fi

# -----------------------------------------------------------------------------
# 데이터 구조
# -----------------------------------------------------------------------------
declare -A gid_to_group   # gid -> groupname (첫 매칭만)
declare -A group_used     # groupname -> 0/1
declare -A group_gid      # groupname -> gid
declare -A gid_used       # gid -> 0/1

BAD_GID=()

# -----------------------------------------------------------------------------
# 1) /etc/group 파싱: 그룹 목록 구축 + /etc/group 멤버(4필드) 있으면 사용중 처리
# -----------------------------------------------------------------------------
while IFS=':' read -r g _ gid members; do
  [[ -z "$g" ]] && continue

  if [[ ! "$gid" =~ ^[0-9]+$ ]]; then
    BAD_GID+=("$g(GID=${gid})")
    continue
  fi

  group_gid["$g"]="$gid"
  group_used["$g"]=0
  gid_used["$gid"]=0

  if [[ -z "${gid_to_group[$gid]+x}" ]]; then
    gid_to_group["$gid"]="$g"
  fi

  members="$(echo "$members" | tr -d ' ')"
  if [[ -n "$members" ]]; then
    group_used["$g"]=1
    gid_used["$gid"]=1
  fi
done < "$GROUP_FILE"

if [[ ${#BAD_GID[@]} -gt 0 ]]; then
  list=$(IFS=', '; echo "${BAD_GID[*]}")
  printf "수동 확인 필요\n/etc/group에 비정상 GID 항목 존재: %s (파일 포맷/수정 이력 확인 필요)\n" "$list"
  exit 0
fi

# -----------------------------------------------------------------------------
# 2) /etc/gshadow 멤버(4필드)도 사용중으로 반영 (가이드 보완)
#    형식: group:passwd:admins:members
# -----------------------------------------------------------------------------
if [[ $gshadow_exists -eq 1 ]]; then
  while IFS=':' read -r g _ _ members; do
    [[ -z "$g" ]] && continue
    [[ -z "${group_gid[$g]+x}" ]] && continue  # group에 없는 항목은 여기서는 무시(환경 따라 다름)

    members="$(echo "$members" | tr -d ' ')"
    if [[ -n "$members" ]]; then
      group_used["$g"]=1
      gid="${group_gid[$g]}"
      [[ "$gid" =~ ^[0-9]+$ ]] && gid_used["$gid"]=1
    fi
  done < "$GSHADOW_FILE"
fi

# -----------------------------------------------------------------------------
# 3) /etc/passwd 기본그룹(GID) 사용 여부 반영
# -----------------------------------------------------------------------------
while IFS=':' read -r user _ uid gid _ _ _; do
  [[ -z "$user" ]] && continue
  [[ ! "$gid" =~ ^[0-9]+$ ]] && continue

  if [[ -n "${gid_to_group[$gid]+x}" ]]; then
    gid_used["$gid"]=1
    gname="${gid_to_group[$gid]}"
    group_used["$gname"]=1
  fi
done < "$PASSWD_FILE"

# -----------------------------------------------------------------------------
# 4) 고아 그룹 분류 (GID 범위 기반)
# -----------------------------------------------------------------------------
ORPHANED_SYS=()   # GID < 1000
ORPHANED_USER=()  # GID >= 1000

for g in "${!group_gid[@]}"; do
  gid="${group_gid[$g]}"
  [[ ! "$gid" =~ ^[0-9]+$ ]] && continue

  if [[ "${group_used[$g]}" -eq 0 ]]; then
    if [[ "$gid" -ge 1000 ]]; then
      ORPHANED_USER+=("$g(GID=$gid)")
    else
      ORPHANED_SYS+=("$g(GID=$gid)")
    fi
  fi
done

sys_cnt=${#ORPHANED_SYS[@]}
user_cnt=${#ORPHANED_USER[@]}

# -----------------------------------------------------------------------------
# 5) 최종 판정 (임계값 제거)
# -----------------------------------------------------------------------------
if [[ "$sys_cnt" -eq 0 && "$user_cnt" -eq 0 ]]; then
  status="양호"
  current_state="(교차 검증 결과) 사용자 연결 없는 고아 그룹 없음(gshadow=$([[ $gshadow_exists -eq 1 ]] && echo 존재 || echo 없음))"
else
  status="수동 확인 필요"

  # 출력 길이 제한(각 20개)
  sys_list=""
  user_list=""

  if [[ "$sys_cnt" -gt 0 ]]; then
    if [[ "$sys_cnt" -gt 20 ]]; then
      sys_list=$(IFS=', '; echo "${ORPHANED_SYS[@]:0:20}")
      sys_list="${sys_list} ..."
    else
      sys_list=$(IFS=', '; echo "${ORPHANED_SYS[*]}")
    fi
  fi

  if [[ "$user_cnt" -gt 0 ]]; then
    if [[ "$user_cnt" -gt 20 ]]; then
      user_list=$(IFS=', '; echo "${ORPHANED_USER[@]:0:20}")
      user_list="${user_list} ..."
    else
      user_list=$(IFS=', '; echo "${ORPHANED_USER[*]}")
    fi
  fi

  if [[ "$user_cnt" -gt 0 && "$sys_cnt" -gt 0 ]]; then
    current_state="고아 그룹 발견: 일반그룹(GID>=1000) ${user_cnt}개: ${user_list}; 시스템그룹(GID<1000) ${sys_cnt}개: ${sys_list} (업무 필요성 확인 후 groupdel 검토, gshadow=$([[ $gshadow_exists -eq 1 ]] && echo 존재 || echo 없음))"
  elif [[ "$user_cnt" -gt 0 ]]; then
    current_state="고아 그룹 발견: 일반그룹(GID>=1000) ${user_cnt}개: ${user_list} (업무 필요성 확인 후 groupdel 검토, gshadow=$([[ $gshadow_exists -eq 1 ]] && echo 존재 || echo 없음))"
  else
    current_state="고아 그룹 발견: 시스템그룹(GID<1000) ${sys_cnt}개: ${sys_list} (대부분 기본 그룹일 수 있으나 불필요 여부 확인 권고, gshadow=$([[ $gshadow_exists -eq 1 ]] && echo 존재 || echo 없음))"
  fi
fi

printf "%s\n%s\n" "$status" "$current_state"
