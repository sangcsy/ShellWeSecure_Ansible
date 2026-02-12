#!/bin/bash

################################################################################
# U-66: 정책에 따른 시스템 로깅 설정 (Ubuntu 24 전용 보강)
#
# 가이드 핵심(요지)
# - (r)syslog 설정 파일에 정책에 따른 로깅 룰이 존재하고
# - 서비스가 동작 중이며
# - 실제 로그 파일이 생성/갱신되고 있는지 확인
#
# 판단 기준(가이드 취지 반영)
# - 양호 : 로깅 서비스 동작 + 필수 facility(인증/cron 등) 룰 존재 + 로그가 실제로 남고 있음
# - 취약 : 로깅 서비스 미동작 또는 필수 룰 부재 또는 로그 미생성/미갱신
# - 수동 확인 필요 : syslog-ng/journald 등 대체 구성(정책 적합성은 파일/정책문서로 확인 필요) 또는
#                    rsyslog 룰은 있으나 환경 특성상 로그 파일 갱신을 확인하기 애매한 경우
################################################################################

status="양호"
current_state=""

TMP_FILE="/tmp/u66_syslog_check_$$.tmp"
trap 'rm -f "$TMP_FILE"' EXIT

# ---- 공통 유틸 ----
strip_comments() {
  sed -e 's/[[:space:]]*#.*$//' -e '/^[[:space:]]*$/d' "$1" 2>/dev/null
}

has_systemctl() { command -v systemctl >/dev/null 2>&1; }
has_journalctl() { command -v journalctl >/dev/null 2>&1; }

is_active_systemctl() {
  local svc="$1"
  has_systemctl || return 1
  systemctl is-active --quiet "$svc" 2>/dev/null
}

mtime_age_minutes() {
  local f="$1"
  [[ -e "$f" ]] || { echo ""; return 0; }
  local now epoch
  now="$(date +%s 2>/dev/null)"
  epoch="$(stat -c %Y "$f" 2>/dev/null)"
  if [[ -n "$now" && -n "$epoch" ]]; then
    echo $(( (now - epoch) / 60 ))
  else
    echo ""
  fi
}

# ---- 1) 로깅 서비스 감지 ----
detect_logging_service() {
  # 우선순위: rsyslog -> syslog-ng -> journald
  if has_systemctl; then
    if systemctl list-unit-files 2>/dev/null | awk '{print $1}' | grep -qx 'rsyslog.service'; then
      is_active_systemctl rsyslog.service && echo "rsyslog:active" || echo "rsyslog:inactive"
      return 0
    fi

    if systemctl list-unit-files 2>/dev/null | awk '{print $1}' | grep -qx 'syslog-ng.service'; then
      is_active_systemctl syslog-ng.service && echo "syslog-ng:active" || echo "syslog-ng:inactive"
      return 0
    fi

    if systemctl list-unit-files 2>/dev/null | awk '{print $1}' | grep -qx 'systemd-journald.service'; then
      is_active_systemctl systemd-journald.service && echo "journald:active" || echo "journald:inactive"
      return 0
    fi
  fi

  # systemctl 불능/없음 대비: 프로세스 기반 보조 탐지(UBUNTU 컨테이너 현실 반영)
  if pgrep -x rsyslogd >/dev/null 2>&1; then
    echo "rsyslog:active"; return 0
  fi
  if pgrep -x syslog-ng >/dev/null 2>&1; then
    echo "syslog-ng:active"; return 0
  fi

  # ★ 추가: journald는 pgrep -x가 아니라 systemd-journald 프로세스명으로 잡힘
  if pgrep -x systemd-journald >/dev/null 2>&1; then
    echo "journald:active"; return 0
  fi

  echo "none:none"
  return 0
}

# ---- 2) rsyslog 점검 ----
collect_rsyslog_config() {
  : > "$TMP_FILE"

  [[ -f /etc/rsyslog.conf ]] && strip_comments /etc/rsyslog.conf >> "$TMP_FILE"

  if [[ -d /etc/rsyslog.d ]]; then
    while IFS= read -r f; do
      strip_comments "$f" >> "$TMP_FILE"
    done < <(find /etc/rsyslog.d -type f -name "*.conf" 2>/dev/null | sort)
  fi
}

has_rule_to_file() {
  # selector + whitespace + ( -/path or /path ) 를 파일로 보며, program/stop(~) 등은 제외
  local re="$1"
  grep -E "$re" "$TMP_FILE" 2>/dev/null | grep -E '[[:space:]]+[-/]'
}

check_rsyslog_policy_rules() {
  local miss=()
  local hit=()

  # Ubuntu에서 흔한 형태도 포함: auth,authpriv.* /var/log/auth.log, authpriv.* -/var/log/auth.log 등
  if has_rule_to_file '^(authpriv\.\*|auth,authpriv\.\*|authpriv\.[^[:space:]]+|auth,authpriv\.[^[:space:]]+)[[:space:]]+' >/dev/null; then
    hit+=("authpriv/auth")
  else
    miss+=("authpriv/auth")
  fi

  # cron.* (Ubuntu: /var/log/cron.log 또는 /var/log/syslog로 들어가기도 함. 그래도 규칙 존재 여부를 본다)
  if has_rule_to_file '^cron\.[^[:space:]]+[[:space:]]+' >/dev/null; then
    hit+=("cron")
  else
    miss+=("cron")
  fi

  # emerg.* *
  if grep -E '^(emerg\.\*|\*\.emerg)[[:space:]]+\*$' "$TMP_FILE" >/dev/null 2>&1; then
    hit+=("emerg(*)")
  else
    miss+=("emerg(*)")
  fi

  # alert -> /dev/console (옵션)
  if grep -E '^(alert\.\*|\*\.alert)[[:space:]]+/dev/console' "$TMP_FILE" >/dev/null 2>&1; then
    hit+=("alert(/dev/console)")
  fi

  RSYSLOG_HIT="$(IFS=','; echo "${hit[*]}")"
  RSYSLOG_MISS="$(IFS=','; echo "${miss[*]}")"

  [[ "${#miss[@]}" -gt 0 ]] && return 1
  return 0
}

check_rsyslog_logs_written() {
  local files=(
    "/var/log/auth.log"
    "/var/log/syslog"
    "/var/log/kern.log"
    "/var/log/daemon.log"
    "/var/log/mail.log"
    "/var/log/cron.log"
    "/var/log/messages"
    "/var/log/secure"
    "/var/log/cron"
    "/var/log/maillog"
  )

  local existing=()
  local fresh=()
  local stale=()

  local threshold_min=1440
  local f age
  for f in "${files[@]}"; do
    [[ -e "$f" ]] || continue
    existing+=("$f")
    age="$(mtime_age_minutes "$f")"
    if [[ -n "$age" && "$age" -le "$threshold_min" ]]; then
      fresh+=("$f")
    else
      stale+=("$f")
    fi
  done

  RSYSLOG_LOG_EXISTING="$(IFS=','; echo "${existing[*]}")"
  RSYSLOG_LOG_FRESH="$(IFS=','; echo "${fresh[*]}")"
  RSYSLOG_LOG_STALE="$(IFS=','; echo "${stale[*]}")"

  [[ "${#existing[@]}" -eq 0 ]] && return 2
  [[ "${#fresh[@]}" -gt 0 ]] && return 0
  return 1
}

# ---- 3) journald 점검 (Ubuntu 기본) ----
check_journald_basic() {
  # ★ 선행 체크 추가: journalctl 없으면 “취약”이 아니라 점검 불가 성격
  if ! has_journalctl; then
    J_STATE="NO_JOURNALCTL"
    return 2
  fi

  # 접근 권한/격리로 journalctl이 실패할 수 있음
  if ! journalctl --no-pager -n 1 >/dev/null 2>&1; then
    J_STATE="NO_ACCESS"
    return 1
  fi

  if [[ -d /var/log/journal ]]; then
    J_STATE="PERSISTENT"
    return 0
  fi

  J_STATE="VOLATILE"
  return 0
}

# ===================== 메인 =====================
det="$(detect_logging_service)"
stype="${det%%:*}"
sstate="${det##*:}"

case "$stype" in
  rsyslog)
    if [[ "$sstate" != "active" ]]; then
      status="취약"
      current_state="rsyslog 설치/감지되나 비활성화(로그 미기록 위험)"
      printf "%s\n%s\n" "$status" "$current_state"
      exit 0
    fi

    if [[ ! -f /etc/rsyslog.conf && ! -d /etc/rsyslog.d ]]; then
      status="취약"
      current_state="rsyslog 실행 중이나 설정 파일(/etc/rsyslog.conf 또는 /etc/rsyslog.d) 없음"
      printf "%s\n%s\n" "$status" "$current_state"
      exit 0
    fi

    collect_rsyslog_config
    if [[ ! -s "$TMP_FILE" ]]; then
      status="취약"
      current_state="rsyslog 설정을 읽었으나(주석 제외) 유효 규칙이 없음"
      printf "%s\n%s\n" "$status" "$current_state"
      exit 0
    fi

    if ! check_rsyslog_policy_rules; then
      status="취약"
      current_state="rsyslog 실행 중이나 필수 로그 정책 누락: [${RSYSLOG_MISS}] (존재: [${RSYSLOG_HIT}])"
      printf "%s\n%s\n" "$status" "$current_state"
      exit 0
    fi

    check_rsyslog_logs_written
    rc=$?
    if [[ "$rc" -eq 0 ]]; then
      status="양호"
      current_state="rsyslog 실행+정책룰 충족([${RSYSLOG_HIT}]); 최근 기록 확인: [${RSYSLOG_LOG_FRESH}]"
    elif [[ "$rc" -eq 2 ]]; then
      status="취약"
      current_state="rsyslog 정책룰은 있으나 로그 파일 미생성(출력 경로/권한/AppArmor/서비스 재시작 필요)"
    else
      status="수동 확인 필요"
      current_state="rsyslog 정책룰 충족([${RSYSLOG_HIT}]); 로그 파일 존재([${RSYSLOG_LOG_EXISTING}])이나 최근 갱신 확인 어려움(이벤트 부족/원격전송만 사용 가능)"
    fi
    ;;

  syslog-ng)
    if [[ "$sstate" != "active" ]]; then
      status="취약"
      current_state="syslog-ng 설치되어 있으나 비활성화(로그 미기록 위험)"
    else
      if [[ -f /etc/syslog-ng/syslog-ng.conf ]]; then
        status="수동 확인 필요"
        current_state="syslog-ng 사용 중(실행). 정책 적합성은 /etc/syslog-ng/syslog-ng.conf의 facility/파일 매핑을 가이드 표에 맞춰 확인 필요"
      else
        status="취약"
        current_state="syslog-ng 실행 중이나 설정 파일(/etc/syslog-ng/syslog-ng.conf) 없음"
      fi
    fi
    ;;

  journald)
    if [[ "$sstate" != "active" ]]; then
      status="취약"
      current_state="systemd-journald 비활성화(로그 미기록 위험)"
      printf "%s\n%s\n" "$status" "$current_state"
      exit 0
    fi

    check_journald_basic
    jrc=$?
    if [[ "$jrc" -eq 2 ]]; then
      status="점검 불가"
      current_state="systemd-journald 감지되나 journalctl 없음(최소 이미지/격리 환경). 로그 수집 체계 확인 필요"
    elif [[ "$jrc" -eq 1 ]]; then
      status="점검 불가"
      current_state="systemd-journald 실행 중이나 journalctl 접근/조회 불가(권한/격리/컨테이너). 수동 확인 필요"
    else
      if [[ "$J_STATE" == "PERSISTENT" ]]; then
        status="수동 확인 필요"
        current_state="systemd-journald 로그 수집 중(영구 저장 /var/log/journal). 가이드의 rsyslog 정책룰(authpriv/cron 등) 충족 여부는 rsyslog 연동 또는 정책 문서로 확인 필요"
      else
        status="취약"
        current_state="systemd-journald 로그 수집은 하나 휘발성 저장(재부팅 시 손실). Storage=persistent 또는 rsyslog 연동 권고"
      fi
    fi
    ;;

  *)
    status="취약"
    current_state="로깅 서비스 감지 실패(rsyslog/syslog-ng/journald 미확인). 서비스/프로세스 및 로그 설정 확인 필요"
    ;;
esac

printf "%s\n%s\n" "$status" "$current_state"
exit 0
