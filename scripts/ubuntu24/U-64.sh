#!/bin/bash
################################################################################
# U-64: 주기적 보안 패치 및 벤더 권고사항 적용 (Linux/Rocky/RHEL 계열)
#
# 가이드 취지(핵심):
#  - "최신 패치 적용"은 환경(폐쇄망/내부레포/운영정책)에 따라 '정책 + 적용 이력'으로 입증하는 항목임
#  - 따라서 OS만으로 '최신'을 100% 단정하지 말고,
#    1) 패치 관리 정책(자동화/문서/정기작업) 존재 여부
#    2) 최근 패치 적용 흔적(업데이트 이력)
#    3) 보안 업데이트 대기 여부(가능하면)
#    4) 커널 업데이트 후 재부팅 필요 여부(가능하면)
#    를 종합해 판정
#
# 판단 기준(가이드 정합):
#  - 양호: (정책 존재) AND (최근 패치 이력 있음) AND (보안 업데이트 대기 없음) AND (재부팅 필요 없음)
#  - 취약: (정책 부재) AND (보안 업데이트 대기/장기 미적용 등으로 주기적 관리 미흡이 명확)
#  - 수동 확인 필요: 레포 접근 불가/폐쇄망 등으로 대기여부 확인 불가, 또는 일부 단서만 존재(정책 문서/증빙 확인 필요)
#
# 출력 규칙:
# 1번째 줄: STATUS (양호|취약|수동 확인 필요|점검 불가)
# 2번째 줄: CURRENT_STATE (요약 문자열)
################################################################################

status="수동 확인 필요"
current_state="패치 관리 상태 확인 필요"

# 운영 기준(조직 정책에 맞게 조정 가능)
PATCH_WINDOW_DAYS=30      # "주기적" 판단용(최근 업데이트 이력)
POLICY_STALE_DAYS=180     # 정책 문서 오래됨 판단용(참고)

# 전역 플래그/결과
has_policy=false
policy_detail=""
has_recent_history="unknown"   # yes/no/unknown
history_detail=""
security_pending="unknown"     # yes/no/unknown
security_detail=""
reboot_needed="unknown"        # yes/no/maybe/unknown
reboot_detail=""
auto_update="unknown"          # enabled/disabled/not_installed/unknown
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

installed_kernel_latest="(unknown)"
if command -v rpm >/dev/null 2>&1; then
  installed_kernel_latest="$(rpm -q --last kernel-core 2>/dev/null | head -1 | awk '{print $1}' | sed 's/^kernel-core-//')"
  if [[ -z "$installed_kernel_latest" ]]; then
    installed_kernel_latest="$(rpm -q --last kernel 2>/dev/null | head -1 | awk '{print $1}' | sed 's/^kernel-//')"
  fi
  [[ -z "$installed_kernel_latest" ]] && installed_kernel_latest="(unknown)"
fi

kernel_detail="kernel_running='${running_kernel}', kernel_installed_latest='${installed_kernel_latest}'"

# ---------- 1) 재부팅 필요 여부(가능하면) ----------
if command -v needs-restarting >/dev/null 2>&1; then
  needs-restarting -r >/dev/null 2>&1
  rc=$?
  if [[ $rc -eq 0 ]]; then
    reboot_needed="no"
    reboot_detail="reboot_needed=no(needs-restarting -r)"
  else
    reboot_needed="yes"
    reboot_detail="reboot_needed=yes(needs-restarting -r)"
  fi
else
  # 보조 추정(정확도 낮음)
  if [[ "$installed_kernel_latest" != "(unknown)" && "$running_kernel" != "(unknown)" ]]; then
    if [[ "$running_kernel" == *"$installed_kernel_latest"* ]]; then
      reboot_needed="no"
      reboot_detail="reboot_needed=no(커널 문자열 일치 추정)"
    else
      reboot_needed="maybe"
      reboot_detail="reboot_needed=maybe(커널 업데이트 후 재부팅 필요 가능)"
    fi
  else
    reboot_needed="unknown"
    reboot_detail="reboot_needed=unknown(needs-restarting 없음)"
  fi
fi

# ---------- 2) 자동 업데이트/정책(자동화) ----------
if command -v systemctl >/dev/null 2>&1; then
  if systemctl list-unit-files 2>/dev/null | grep -q '^dnf-automatic\.timer'; then
    if systemctl is-enabled dnf-automatic.timer >/dev/null 2>&1; then
      auto_update="enabled"
      auto_detail="dnf-automatic.timer=enabled"
    else
      auto_update="disabled"
      auto_detail="dnf-automatic.timer=disabled"
    fi
  else
    auto_update="not_installed"
    auto_detail="dnf-automatic.timer=not_installed"
  fi
else
  auto_update="unknown"
  auto_detail="systemctl 없음"
fi

# ---------- 3) 패치 정책 문서(증빙) ----------
# "문서가 있어야만 정책"으로 강제하지 말고, 있으면 강한 근거로 인정.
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
# dnf history의 포맷은 배포판/로케일에 따라 흔들려서, 'YYYY-MM-DD HH:MM' 패턴을 보수적으로 탐지
check_last_update() {
  local dt=""
  local epoch=""
  local age_days=""

  if command -v dnf >/dev/null 2>&1; then
    local line
    line="$(dnf -q history list 2>/dev/null | awk '
      /^[0-9]+[[:space:]]*\|/ {
        # update/upgrade/security/U 액션 관련 흔적 우선
        if ($0 ~ / update / || $0 ~ / upgrade / || $0 ~ /security/ || $0 ~ /\|[[:space:]]*U[[:space:]]*\|/) {
          print $0; exit
        }
      }')"
    if [[ -n "$line" ]]; then
      dt="$(echo "$line" | grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2}[[:space:]]+[0-9]{2}:[0-9]{2}' | head -1)"
    fi
  elif command -v yum >/dev/null 2>&1; then
    # yum history도 환경에 따라 포맷이 달라서, 우선 date 패턴만 찾음
    local line
    line="$(yum -q history list 2>/dev/null | head -30)"
    dt="$(echo "$line" | grep -oE '[0-9]{4}-[0-9]{2}-[0-9]{2}[[:space:]]+[0-9]{2}:[0-9]{2}' | head -1)"
  fi

  if [[ -n "$dt" ]]; then
    epoch="$(date -d "$dt" +%s 2>/dev/null || echo "")"
    if is_int "$epoch"; then
      age_days=$(( (now_epoch - epoch) / 86400 ))
      history_detail="last_update='${dt}'(${age_days}d ago)"
      if [[ "$age_days" -le "$PATCH_WINDOW_DAYS" ]]; then
        has_recent_history="yes"
      else
        has_recent_history="no"
      fi
      return 0
    fi
  fi

  # 최후: rpm --last (정확히 "패치"는 아니지만 변경 흔적)
  if command -v rpm >/dev/null 2>&1; then
    local rpmdt
    rpmdt="$(rpm -qa --last 2>/dev/null | head -1 | awk '{print $3, $4, $5, $6, $7}' | xargs)"
    if [[ -n "$rpmdt" ]]; then
      epoch="$(date -d "$rpmdt" +%s 2>/dev/null || echo "")"
      if is_int "$epoch"; then
        age_days=$(( (now_epoch - epoch) / 86400 ))
        history_detail="last_rpm_change='${rpmdt}'(${age_days}d ago)"
        # rpm변경은 업데이트와 동일시하면 오탐 가능 -> unknown 처리(수동 확인 근거로만)
        has_recent_history="unknown"
        return 0
      fi
    fi
  fi

  has_recent_history="unknown"
  history_detail="update_history=unavailable"
  return 0
}
check_last_update

# ---------- 5) 보안 업데이트 대기 여부 ----------
# 레포 접근/권한/폐쇄망이면 unknown으로 둠(가이드 취지에 맞게 수동 확인)
check_security_updates() {
  if command -v dnf >/dev/null 2>&1; then
    # updateinfo는 repo/metadata 필요
    local sec_lines
    sec_lines="$(dnf -q updateinfo list security 2>/dev/null | awk 'NF{c++} END{print c+0}')"
    if is_int "$sec_lines"; then
      if [[ "$sec_lines" -gt 0 ]]; then
        security_pending="yes"
        local sample
        sample="$(dnf -q updateinfo list security 2>/dev/null | head -5 | awk '{print $3}' | tr '\n' ' ' | xargs)"
        security_detail="security_updates_pending=${sec_lines}(ex: ${sample})"
        return 0
      else
        security_pending="no"
        security_detail="security_updates_pending=0"
        return 0
      fi
    fi
    security_pending="unknown"
    security_detail="security_updates_check=failed(dnf updateinfo)"
    return 0
  elif command -v yum >/dev/null 2>&1; then
    # yum updateinfo는 플러그인 필요할 수 있음
    local out
    out="$(yum -q updateinfo list security 2>/dev/null)"
    if [[ -n "$out" ]]; then
      local cnt
      cnt="$(echo "$out" | awk 'NF{c++} END{print c+0}')"
      if [[ "$cnt" -gt 0 ]]; then
        security_pending="yes"
        security_detail="security_updates_pending>=1(yum updateinfo)"
      else
        security_pending="no"
        security_detail="security_updates_pending=0(yum updateinfo)"
      fi
      return 0
    fi
    security_pending="unknown"
    security_detail="security_updates_check=failed(yum updateinfo/plugin/repo)"
    return 0
  else
    security_pending="unknown"
    security_detail="package_manager_not_found(dnf/yum)"
    return 0
  fi
}
check_security_updates

# ---------- 최종 판정(가이드 기준 맞춤) ----------
# 1) 재부팅 필요가 yes면: "적용했어도 운영 반영이 안 된 상태"로 보기 쉬워 취약 쪽으로 강하게
if [[ "$reboot_needed" == "yes" ]]; then
  # 정책이 있더라도 운영 반영이 안 된 상태면 리스크가 큼 -> 취약
  status="취약"
  current_state="재부팅 필요 상태로 패치 반영 미흡 가능. ${os_detail}; ${kernel_detail}; ${reboot_detail}; ${history_detail}; ${security_detail}; ${auto_detail}; ${policy_detail}"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# 2) 보안 업데이트가 '대기 중'이고 정책도 없으면 -> 취약 (가이드의 취약 케이스에 부합)
if [[ "$security_pending" == "yes" && "$has_policy" != true && "$auto_update" != "enabled" ]]; then
  status="취약"
  current_state="보안 업데이트 대기 + 정책/자동화 근거 없음. ${os_detail}; ${kernel_detail}; ${security_detail}; ${history_detail}; ${auto_detail}; ${policy_detail}; ${reboot_detail}"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# 3) 양호 조건: 정책(문서 또는 자동화) + 최근 패치 이력(yes) + 보안 업데이트 대기 없음(확인 가능하면 no) + 재부팅 필요 no
policy_ok=false
if [[ "$has_policy" == true || "$auto_update" == "enabled" ]]; then
  policy_ok=true
fi

if [[ "$policy_ok" == true && "$has_recent_history" == "yes" && ( "$security_pending" == "no" || "$security_pending" == "unknown" ) && "$reboot_needed" == "no" ]]; then
  # security_pending이 unknown인 경우도 '폐쇄망'이면 흔한 정상 -> 단정하지 않고 "정책+이력"로 양호 인정(가이드: 정책 수립/관리 확인)
  status="양호"
  current_state="주기적 패치 관리 근거 확인(정책/자동화 + 최근 적용). ${os_detail}; ${kernel_detail}; ${history_detail}; ${security_detail}; ${auto_detail}; ${policy_detail}; ${reboot_detail}"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# 4) 그 외: 수동 확인 필요(가이드 취지상 문서/운영기록 확인으로 결론)
status="수동 확인 필요"
current_state="OS만으로 최신성 단정 어려움(정책/적용 기록 확인 필요). ${os_detail}; ${kernel_detail}; ${history_detail}; ${security_detail}; ${auto_detail}; ${policy_detail}; ${reboot_detail}"

printf "%s\n%s\n" "$status" "$current_state"
exit 0
