#!/bin/bash
################################################################################
# U-64 (Ubuntu 24 전용): 주기적 보안 패치 및 벤더 권고사항 적용
#
# 판단 기준(가이드 정합):
#  - 양호: (정책 존재) AND (최근 패치 이력 있음) AND (보안 업데이트 대기 없음 또는 확인불가(폐쇄망)일 때 정책+이력 근거) AND (재부팅 필요 없음)
#  - 취약: (정책 부재) AND (보안 업데이트 대기/장기 미적용 등으로 주기적 관리 미흡이 명확)
#  - 수동 확인 필요: 레포 접근 불가/폐쇄망 등으로 대기여부 확인 불가, 또는 일부 단서만 존재(정책 문서/증빙 확인 필요)
#
# 출력 규칙:
# 1행: STATUS (양호|취약|수동 확인 필요|점검 불가)
# 2행: CURRENT_STATE (요약 문자열)
################################################################################

status="수동 확인 필요"
current_state="패치 관리 상태 확인 필요"

PATCH_WINDOW_DAYS=30
POLICY_STALE_DAYS=180

has_policy=false
policy_detail=""

has_recent_history="unknown"     # yes/no/unknown
history_detail=""

security_pending="unknown"       # yes/no/unknown
security_detail=""

reboot_needed="unknown"          # yes/no/unknown
reboot_detail=""

auto_update="unknown"            # enabled/disabled/not_installed/unknown
auto_detail=""

kernel_detail=""
os_detail=""

# ---------- util ----------
is_int() { [[ "$1" =~ ^-?[0-9]+$ ]]; }

now_epoch="$(date +%s 2>/dev/null || echo "")"
if ! is_int "$now_epoch"; then
  status="점검 불가"
  current_state="현재 시간 확인 실패(date 명령 확인 필요)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# ---------- 0) OS / Kernel ----------
os_pretty="$(grep -E '^PRETTY_NAME=' /etc/os-release 2>/dev/null | cut -d= -f2- | tr -d '"')"
[[ -z "$os_pretty" ]] && os_pretty="(unknown)"
os_detail="OS='${os_pretty}'"

running_kernel="$(uname -r 2>/dev/null)"
[[ -z "$running_kernel" ]] && running_kernel="(unknown)"
kernel_detail="kernel_running='${running_kernel}'"

# ---------- 1) 재부팅 필요 여부 ----------
if [[ -f /var/run/reboot-required ]]; then
  reboot_needed="yes"
  reboot_detail="reboot_needed=yes(/var/run/reboot-required)"
else
  reboot_needed="no"
  reboot_detail="reboot_needed=no(/var/run/reboot-required not present)"
fi

# ---------- 2) 자동 업데이트/정책(자동화) ----------
#  - 서비스: unattended-upgrades.service (존재/enable 여부는 환경에 따라)
#  - 설정: /etc/apt/apt.conf.d/20auto-upgrades (APT::Periodic::*)
auto_update="unknown"
auto_detail=""

if command -v systemctl >/dev/null 2>&1; then
  if systemctl list-unit-files 2>/dev/null | awk '{print $1}' | grep -qx 'unattended-upgrades.service'; then
    if systemctl is-enabled unattended-upgrades.service >/dev/null 2>&1; then
      auto_update="enabled"
      auto_detail="unattended-upgrades.service=enabled"
    else
      auto_update="disabled"
      auto_detail="unattended-upgrades.service=disabled"
    fi
  else
    auto_update="not_installed"
    auto_detail="unattended-upgrades.service=not_installed"
  fi
else
  auto_update="unknown"
  auto_detail="systemctl 없음"
fi

# APT periodic 설정도 같이 참고(서비스가 disabled라도 periodic이 켜질 수 있음)
if [[ -f /etc/apt/apt.conf.d/20auto-upgrades ]]; then
  periodic="$(grep -E '^[[:space:]]*APT::Periodic::(Update-Package-Lists|Unattended-Upgrade)[[:space:]]+' /etc/apt/apt.conf.d/20auto-upgrades 2>/dev/null | tr '\n' ' ' | xargs)"
  [[ -n "$periodic" ]] && auto_detail="${auto_detail}; 20auto-upgrades='${periodic}'"
fi

# ---------- 3) 패치 정책 문서(증빙) ----------
check_patch_policy_document() {
  local policy_locations=(
    "/etc/security/patch-policy.txt"
    "/etc/security/patch-policy.md"
    "/etc/patch-management.conf"
    "/var/log/patch-history.log"
    "/root/patch-policy.txt"
    "/root/patch-policy.md"
    "/usr/local/etc/patch-policy.txt"
  )

  local found=""
  for p in "${policy_locations[@]}"; do
    if [[ -f "$p" ]]; then
      found="$p"
      break
    fi
  done

  if [[ -n "$found" ]]; then
    has_policy=true
    local mtime="$(stat -c %Y "$found" 2>/dev/null || echo "")"
    if is_int "$mtime"; then
      local age=$(( (now_epoch - mtime) / 86400 ))
      if [[ "$age" -le "$POLICY_STALE_DAYS" ]]; then
        policy_detail="policy_doc='${found}'(updated ${age}d ago)"
      else
        policy_detail="policy_doc='${found}'(old: ${age}d ago)"
      fi
    else
      policy_detail="policy_doc='${found}'(mtime unknown)"
    fi
  else
    has_policy=false
    policy_detail="policy_doc=not_found"
  fi
}
check_patch_policy_document

# ---------- 4) 최근 업데이트 이력 ----------
# apt history: /var/log/apt/history.log (rotated: .1, .2.gz ...)
# 간단히 현재 history.log에서 마지막 End-Date를 뽑고, 없으면 dpkg.log에서 마지막 install/upgrade 날짜로 보조
check_last_update() {
  local dt="" epoch="" age_days=""

  if [[ -r /var/log/apt/history.log ]]; then
    dt="$(grep -E '^[[:space:]]*End-Date:' /var/log/apt/history.log 2>/dev/null | tail -n 1 | sed 's/^[[:space:]]*End-Date:[[:space:]]*//')"
    # 예: 2026-02-12  08:15:32
    dt="$(echo "$dt" | sed 's/[[:space:]]\{2,\}/ /g')"
  fi

  if [[ -n "$dt" ]]; then
    epoch="$(date -d "$dt" +%s 2>/dev/null || echo "")"
    if is_int "$epoch"; then
      age_days=$(( (now_epoch - epoch) / 86400 ))
      history_detail="last_apt_history_end='${dt}'(${age_days}d ago)"
      if [[ "$age_days" -le "$PATCH_WINDOW_DAYS" ]]; then
        has_recent_history="yes"
      else
        has_recent_history="no"
      fi
      return 0
    fi
  fi

  # fallback: dpkg.log (install/upgrade)
  if [[ -r /var/log/dpkg.log ]]; then
    # YYYY-MM-DD HH:MM:SS upgrade|install
    dt="$(grep -E '^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2} (upgrade|install) ' /var/log/dpkg.log 2>/dev/null | tail -n 1 | awk '{print $1" "$2}')"
    if [[ -n "$dt" ]]; then
      epoch="$(date -d "$dt" +%s 2>/dev/null || echo "")"
      if is_int "$epoch"; then
        age_days=$(( (now_epoch - epoch) / 86400 ))
        history_detail="last_dpkg_change='${dt}'(${age_days}d ago)"
        if [[ "$age_days" -le "$PATCH_WINDOW_DAYS" ]]; then
          has_recent_history="yes"
        else
          has_recent_history="no"
        fi
        return 0
      fi
    fi
  fi

  has_recent_history="unknown"
  history_detail="update_history=unavailable(apt/dpkg log)"
  return 0
}
check_last_update

# ---------- 5) 보안 업데이트 대기 여부 ----------
# 가능한 경우:
#  - apt list --upgradable 로 업그레이드 목록 획득(네트워크/레포 접근 필요)
#  - Ubuntu 보안 업데이트는 보통 *-security pocket에서 들어오므로, apt-cache policy로 후보 판단은 무겁고 불안정
# 여기선 "업그레이드 대상 존재"만으로 pending=yes로 두고,
# 레포 접근 실패/출력 부재는 unknown으로 둠.
check_security_updates() {
  if ! command -v apt >/dev/null 2>&1; then
    security_pending="unknown"
    security_detail="apt 명령 없음"
    return 0
  fi

  # apt list --upgradable 는 stderr에 경고가 섞일 수 있어 보수적으로 처리
  local out
  out="$(LC_ALL=C apt list --upgradable 2>/dev/null | sed '/^Listing\.\.\./d')"

  # 레포 접근 불가면 결과가 비어 있을 수도 있으니, "0개"와 "실패"를 구분하기가 어려움
  # -> 출력이 비어있으면 unknown으로 두고, upgradable이 명확히 있으면 yes
  if [[ -n "$out" ]]; then
    local cnt
    cnt="$(echo "$out" | awk 'NF{c++} END{print c+0}')"
    if is_int "$cnt" && [[ "$cnt" -gt 0 ]]; then
      security_pending="yes"
      sample="$(echo "$out" | head -5 | awk -F/ '{print $1}' | tr '\n' ' ' | xargs)"
      security_detail="upgradable_packages=${cnt}(sample: ${sample})"
      return 0
    else
      security_pending="no"
      security_detail="upgradable_packages=0"
      return 0
    fi
  fi

  security_pending="unknown"
  security_detail="upgradable_check=unknown(apt output empty/blocked repo)"
  return 0
}
check_security_updates

# ---------- 최종 판정 ----------
# 1) 재부팅 필요 yes면: 운영 반영 미흡 가능 -> 취약
if [[ "$reboot_needed" == "yes" ]]; then
  status="취약"
  current_state="재부팅 필요 상태로 패치 반영 미흡 가능. ${os_detail}; ${kernel_detail}; ${reboot_detail}; ${history_detail}; ${security_detail}; ${auto_detail}; ${policy_detail}"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# 2) 보안(업그레이드) 대기 yes + 정책/자동화 근거 없음 -> 취약
if [[ "$security_pending" == "yes" && "$has_policy" != true && "$auto_update" != "enabled" ]]; then
  status="취약"
  current_state="업데이트 대기 + 정책/자동화 근거 없음. ${os_detail}; ${kernel_detail}; ${security_detail}; ${history_detail}; ${auto_detail}; ${policy_detail}; ${reboot_detail}"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# 3) 양호 조건: 정책(문서 또는 자동화) + 최근 이력(yes) + (업그레이드 대기 no 또는 unknown) + 재부팅 필요 no
policy_ok=false
if [[ "$has_policy" == true || "$auto_update" == "enabled" ]]; then
  policy_ok=true
fi

if [[ "$policy_ok" == true && "$has_recent_history" == "yes" && ( "$security_pending" == "no" || "$security_pending" == "unknown" ) && "$reboot_needed" == "no" ]]; then
  status="양호"
  current_state="주기적 패치 관리 근거 확인(정책/자동화 + 최근 적용). ${os_detail}; ${kernel_detail}; ${history_detail}; ${security_detail}; ${auto_detail}; ${policy_detail}; ${reboot_detail}"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# 4) 그 외: 수동 확인 필요
status="수동 확인 필요"
current_state="OS만으로 최신성 단정 어려움(정책/적용 기록 확인 필요). ${os_detail}; ${kernel_detail}; ${history_detail}; ${security_detail}; ${auto_detail}; ${policy_detail}; ${reboot_detail}"
printf "%s\n%s\n" "$status" "$current_state"
exit 0
