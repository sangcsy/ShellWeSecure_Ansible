#!/bin/bash

################################################################################
# KISA 취약점 분석: U-49 (Ubuntu 24 전용)
# 항목명: DNS 보안 버전 패치
# 점검 내용: BIND 최신 버전 사용 유무 및 주기적 보안 패치 여부 점검
# 판단 기준:
#   양호: 주기적으로 패치를 관리하는 경우
#   취약: 주기적으로 패치를 관리하고 있지 않은 경우
# 위험도: 상
################################################################################

status="양호"
current_state="DNS(BIND) 서비스 미사용(N/A)"

# --------------------------------------------------
# systemd active/enabled
# --------------------------------------------------
is_active() {
  command -v systemctl >/dev/null 2>&1 || return 1
  systemctl is-active --quiet "$1" 2>/dev/null
}

is_enabled() {
  command -v systemctl >/dev/null 2>&1 || return 1
  systemctl is-enabled --quiet "$1" 2>/dev/null
}

# --------------------------------------------------
# Ubuntu: 업데이트 필요 여부(apt-cache policy)
# 반환:
#   0: update available
#   1: no update
#   2: unknown
# --------------------------------------------------
check_update_available_apt() {
  local p="$1"
  local installed candidate

  command -v apt-cache >/dev/null 2>&1 || return 2
  command -v dpkg >/dev/null 2>&1 || return 2

  installed="$(apt-cache policy "$p" 2>/dev/null | awk -F': ' '/Installed:/{print $2; exit}')"
  candidate="$(apt-cache policy "$p" 2>/dev/null | awk -F': ' '/Candidate:/{print $2; exit}')"

  if [[ -z "$installed" || -z "$candidate" || "$installed" == "(none)" || "$candidate" == "(none)" ]]; then
    return 2
  fi

  if dpkg --compare-versions "$candidate" gt "$installed"; then
    return 0
  elif dpkg --compare-versions "$candidate" eq "$installed"; then
    return 1
  else
    return 2
  fi
}

# --------------------------------------------------
# 1) DNS(BIND) 사용 여부
# Ubuntu에서는 보통 bind9.service
# --------------------------------------------------
used_any=false
if is_active "bind9.service" || is_enabled "bind9.service" || \
   is_active "named.service" || is_enabled "named.service"; then
  used_any=true
fi

if [[ "$used_any" != true ]]; then
  status="양호"
  current_state="DNS(BIND) 서비스 미사용(active/enabled 아님)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# --------------------------------------------------
# 2) 버전 확인
#  - 우선 named -v
#  - 대체: dpkg-query로 bind9 버전
# --------------------------------------------------
ver_info="unknown"

if command -v named >/dev/null 2>&1; then
  ver_info="$(named -v 2>/dev/null | head -n 1 | tr -s ' ')"
fi

if [[ -z "$ver_info" || "$ver_info" == "unknown" ]]; then
  if command -v dpkg-query >/dev/null 2>&1; then
    pkgver="$(dpkg-query -W -f='${Version}' bind9 2>/dev/null)"
    if [[ -n "$pkgver" ]]; then
      ver_info="bind9 ${pkgver}"
    fi
  fi
fi

if [[ -z "$ver_info" || "$ver_info" == "unknown" ]]; then
  status="점검 불가"
  current_state="bind9 서비스 active/enabled이나 버전 확인 불가(named/dpkg-query 확인 필요)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# --------------------------------------------------
# 3) 업데이트 필요 여부(자동 판정)
# Ubuntu 패키지: bind9 / bind9-utils / libbind9-*
#  - 최소: bind9만으로도 '보안 패치 적용 여부' 신호로 사용 가능
#  - 보수적으로 utils도 같이 확인(둘 중 하나라도 업데이트 필요하면 취약)
# --------------------------------------------------
need_update=false
unknown=false

pkgs=("bind9" "bind9-utils")

for p in "${pkgs[@]}"; do
  # 설치 안됐는데 서비스가 돌 수는 있지만(컨테이너/커스텀) 드물어서,
  # policy가 unknown이면 unknown 처리
  if check_update_available_apt "$p"; then
    need_update=true
  else
    rc=$?
    if [[ $rc -eq 2 ]]; then
      unknown=true
    fi
  fi
done

if [[ "$need_update" == true ]]; then
  status="취약"
  current_state="DNS(BIND) 사용: 버전=${ver_info}; BIND 업데이트 필요(apt policy: candidate > installed)"
elif [[ "$unknown" == true ]]; then
  status="수동 확인 필요"
  current_state="DNS(BIND) 사용: 버전=${ver_info}; repo/캐시/네트워크 등으로 최신 여부 자동판단 불가(apt policy 확인 필요)"
else
  status="양호"
  current_state="DNS(BIND) 사용: 버전=${ver_info}; BIND 업데이트 필요 없음"
fi

printf "%s\n%s\n" "$status" "$current_state"
