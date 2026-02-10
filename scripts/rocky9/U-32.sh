#!/bin/bash
################################################################################
# KISA 취약점 분석: U-32
# 항목명: 홈 디렉토리로 지정한 디렉토리의 존재 관리
# 점검 내용: /etc/passwd에 등록된 사용자 홈 디렉토리 존재 여부 확인
# 판단 기준(가이드):
#   양호: 홈 디렉토리가 존재하지 않는 계정이 발견되지 않는 경우
#   취약: 홈 디렉토리가 존재하지 않는 계정이 발견된 경우
# 위험도: 중
#
# 보강: NFS/네트워크 홈 디렉토리 마운트 장애 의심 케이스를 current_state에 별도 표기
################################################################################

status="양호"
current_state="홈 디렉토리가 존재하지 않는 계정이 발견되지 않았습니다."

vuln_users=()
nfs_suspects=()

UID_MIN=1000

has_cmd() { command -v "$1" >/dev/null 2>&1; }

is_non_login_shell() {
  local sh="$1"
  [[ -z "$sh" ]] && return 0
  [[ "$sh" =~ (false|nologin)$ ]] && return 0
  [[ -f /etc/shells ]] && grep -qxF "$sh" /etc/shells 2>/dev/null || return 0
  return 1
}

is_nfs_path_configured() {
  local path="$1"
  [[ -f /etc/fstab ]] || return 1

  # /etc/fstab 내 nfs/nfs4 마운트 포인트 목록과 prefix 매칭
  while read -r mp; do
    [[ -z "$mp" ]] && continue
    [[ "$path" == "$mp" || "$path" == "$mp/"* ]] && return 0
  done < <(
    awk '
      $1 !~ /^#/ && NF >= 3 {
        mp=$2; fstype=$3;
        if (fstype ~ /^nfs4?$/) print mp;
      }
    ' /etc/fstab 2>/dev/null
  )

  return 1
}

is_nfs_path_mounted_now() {
  local path="$1"
  if has_cmd findmnt; then
    findmnt -T "$path" -n -o FSTYPE 2>/dev/null | grep -qE '^nfs4?$' && return 0
    return 1
  fi

  # findmnt 없으면 mount 출력으로 간단 판별(정확도는 떨어짐)
  mount 2>/dev/null | grep -qE " type nfs4? " && return 0
  return 1
}

while IFS=: read -r user _ uid _ _ home shell; do
  # 로그인 불가 계정 제외
  [[ "$uid" -lt "$UID_MIN" ]] && continue
  is_non_login_shell "$shell" && continue

  # home 필드 비정상(비어있음/루트 지정) => 존재하지 않음으로 간주(취약)
  if [[ -z "$home" || "$home" == "/" ]]; then
    vuln_users+=("${user}(home=${home:-EMPTY})")
    continue
  fi

  # 홈 디렉토리는 "디렉토리"로 존재해야 함
  if [[ ! -d "$home" ]]; then
    vuln_users+=("${user}(${home})")

    # NFS 의심: fstab에는 NFS로 잡혀 있는데 현재 마운트가 안 된 경우
    if is_nfs_path_configured "$home" && ! is_nfs_path_mounted_now "$home"; then
      nfs_suspects+=("${user}(${home})")
    fi
  fi
done < /etc/passwd

if (( ${#vuln_users[@]} > 0 )); then
  status="취약"
  current_state="홈 디렉토리가 존재하지 않는 계정: ${vuln_users[*]}"
  if (( ${#nfs_suspects[@]} > 0 )); then
    current_state+=" | NFS/네트워크 홈 마운트 장애 의심: ${nfs_suspects[*]}"
  fi
fi

printf "%s\n%s\n" "$status" "$current_state"
