#!/bin/bash

################################################################################
# U-66: 정책에 따른 시스템 로깅 설정 (Linux 중심: rsyslog 기준, journald 보조)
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
  # 주석/빈줄 제거(; 앞뒤 공백 포함)
  sed -e 's/[[:space:]]*#.*$//' -e '/^[[:space:]]*$/d' "$1" 2>/dev/null
}

is_active_systemctl() {
  local svc="$1"
  systemctl is-active --quiet "$svc" 2>/dev/null
}

is_enabled_systemctl() {
  local svc="$1"
  systemctl is-enabled --quiet "$svc" 2>/dev/null
}

mtime_age_minutes() {
  # 파일이 없으면 빈값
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
  if systemctl list-unit-files 2>/dev/null | grep -q '^rsyslog\.service'; then
    if is_active_systemctl rsyslog; then
      echo "rsyslog:active"
    else
      echo "rsyslog:inactive"
    fi
    return 0
  fi

  if systemctl list-unit-files 2>/dev/null | grep -q '^syslog-ng\.service'; then
    if is_active_systemctl syslog-ng; then
      echo "syslog-ng:active"
    else
      echo "syslog-ng:inactive"
    fi
    return 0
  fi

  # journald는 systemd 환경이면 기본 존재
  if systemctl list-unit-files 2>/dev/null | grep -q '^systemd-journald\.service'; then
    if is_active_systemctl systemd-journald; then
      echo "journald:active"
    else
      echo "journald:inactive"
    fi
    return 0
  fi

  # systemctl이 없거나 목록이 안 잡히는 환경(최소 안전망)
  if pgrep -x rsyslogd >/dev/null 2>&1; then
    echo "rsyslog:active"
    return 0
  fi
  if pgrep -x syslog-ng >/dev/null 2>&1; then
    echo "syslog-ng:active"
    return 0
  fi

  echo "none:none"
  return 0
}

# ---- 2) rsyslog 점검 (가이드 LINUX 파트 정합성 최우선) ----
collect_rsyslog_config() {
  # /etc/rsyslog.conf + /etc/rsyslog.d/*.conf
  : > "$TMP_FILE"

  if [[ -f /etc/rsyslog.conf ]]; then
    strip_comments /etc/rsyslog.conf >> "$TMP_FILE"
  fi

  if [[ -d /etc/rsyslog.d ]]; then
    # 파일 순서는 영향이 있을 수 있으나 "존재 여부 점검" 목적이므로 전체 합침
    while IFS= read -r f; do
      strip_comments "$f" >> "$TMP_FILE"
    done < <(find /etc/rsyslog.d -type f -name "*.conf" 2>/dev/null | sort)
  fi
}

has_rule_to_file() {
  # facility/selector가 파일(또는 -파일)로 떨어지는지 확인
  # 예: authpriv.* /var/log/secure
  # 예: *.info;mail.none;authpriv.none;cron.none /var/log/messages
  local re="$1"
  grep -E "$re" "$TMP_FILE" 2>/dev/null | grep -E '(^|[[:space:]])[-/]'
}

check_rsyslog_policy_rules() {
  # 가이드 예시를 기준으로 "필수"로 보는 것:
  # - 인증(authpriv.* 또는 auth,authpriv.*)이 파일로 기록
  # - cron.* 이 파일로 기록
  # - (가능하면) *.info... /var/log/messages 같은 기본 룰
  # - emerg.* * (or *.emerg *) 같은 긴급 룰
  local miss=()
  local hit=()

  # 1) authpriv/auth
  if has_rule_to_file '^(authpriv\.\*|auth,authpriv\.\*|authpriv\.[^[:space:]]+|auth,authpriv\.[^[:space:]]+)[[:space:]]+' >/dev/null; then
    hit+=("authpriv/auth")
  else
    miss+=("authpriv/auth")
  fi

  # 2) cron
  if has_rule_to_file '^cron\.[^[:space:]]+[[:space:]]+' >/dev/null; then
    hit+=("cron")
  else
    miss+=("cron")
  fi

  # 3) 기본 messages 룰 (가이드 예시)
  if has_rule_to_file '^\*\.info;mail\.none;authpriv\.none;cron\.none[[:space:]]+' >/dev/null; then
    hit+=("messages(*.info...)")
  else
    # 배포판/정책에 따라 다를 수 있어 “필수”는 아니지만 상태 설명에 반영
    :
  fi

  # 4) emerg (가이드 예시: emerg.* *)
  if grep -E '^(emerg\.\*|\*\.emerg)[[:space:]]+\*$' "$TMP_FILE" >/dev/null 2>&1; then
    hit+=("emerg(*)")
  else
    # 없다고 바로 취약 단정까지는 과하지만, 가이드 표에 있으므로 누락으로 보고
    miss+=("emerg(*)")
  fi

  # 5) alert -> /dev/console (가이드 예시)
  if grep -E '^(alert\.\*|\*\.alert)[[:space:]]+/dev/console' "$TMP_FILE" >/dev/null 2>&1; then
    hit+=("alert(/dev/console)")
  fi

  # 결과 출력용
  RSYSLOG_HIT="$(IFS=','; echo "${hit[*]}")"
  RSYSLOG_MISS="$(IFS=','; echo "${miss[*]}")"

  if [[ "${#miss[@]}" -gt 0 ]]; then
    return 1
  fi
  return 0
}

check_rsyslog_logs_written() {
  # "로그를 남기고 있는 경우"를 근거로, 대표 로그 파일이 최근에 갱신되는지 확인
  # (RHEL/Rocky: /var/log/messages, /var/log/secure, /var/log/cron, /var/log/maillog)
  local files=(
    "/var/log/messages"
    "/var/log/secure"
    "/var/log/cron"
    "/var/log/maillog"
    "/var/log/auth.log"
    "/var/log/syslog"
    "/var/log/mail.log"
    "/var/log/cron.log"
  )

  local existing=()
  local fresh=()
  local stale=()

  local threshold_min=1440  # 24시간(너무 빡세면 오탐 가능하지만, "남기고 있다"의 최소 근거로 사용)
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

  # 로그 파일이 하나도 없으면 "남기는지" 증거 부족
  if [[ "${#existing[@]}" -eq 0 ]]; then
    return 2
  fi

  # 최근 갱신되는 파일이 하나라도 있으면 OK
  if [[ "${#fresh[@]}" -gt 0 ]]; then
    return 0
  fi

  # 파일은 있으나 최근 갱신이 안 되면 애매(서비스는 도는데 입력이 없을 수도 있음)
  return 1
}

# ---- 3) journald 점검 (가이드가 syslog 기준이라 “대체구성=수동 확인 필요”로 처리) ----
check_journald_basic() {
  # journald가 동작하고, 로그가 조회 가능하면 최소 수집은 OK
  if ! journalctl --no-pager -n 1 >/dev/null 2>&1; then
    J_STATE="NO_LOGS"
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
      current_state="rsyslog 설치되어 있으나 비활성화(로그 미기록 위험)"
      printf "%s\n%s\n" "$status" "$current_state"
      exit 0
    fi

    if [[ ! -f /etc/rsyslog.conf && ! -d /etc/rsyslog.d ]]; then
      status="취약"
      current_state="rsyslog 실행 중이나 설정 파일(/etc/rsyslog.conf 또는 /etc/rsyslog.d)이 없음"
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
      # 필수 룰 누락 = 가이드 기준 "정책에 따라 설정되어 있지 않음" 쪽으로 판단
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
      # 룰은 있는데 파일이 전혀 없음: 설정 경로나 권한/SELinux/재시작 문제 가능
      status="취약"
      current_state="rsyslog 정책룰은 있으나 로그 파일 미생성(출력 경로/권한/SELinux/서비스 재시작 필요)"
    else
      # 파일은 있으나 최근 갱신 증거가 약함 -> “남기고 있는 경우”를 확답하기 애매
      status="수동 확인 필요"
      current_state="rsyslog 정책룰 충족([${RSYSLOG_HIT}]); 로그 파일 존재([${RSYSLOG_LOG_EXISTING}])이나 최근 갱신 확인 어려움(트래픽/이벤트 부족 가능)"
    fi
    ;;

  syslog-ng)
    if [[ "$sstate" != "active" ]]; then
      status="취약"
      current_state="syslog-ng 설치되어 있으나 비활성화(로그 미기록 위험)"
      printf "%s\n%s\n" "$status" "$current_state"
      exit 0
    fi

    # 가이드는 syslog/rsyslog.conf 기반 예시라, syslog-ng는 정책 적합성 확인이 필요
    if [[ -f /etc/syslog-ng/syslog-ng.conf ]]; then
      status="수동 확인 필요"
      current_state="syslog-ng 사용 중(실행). 정책 적합성은 /etc/syslog-ng/syslog-ng.conf의 facility/파일 매핑을 가이드 표에 맞춰 확인 필요"
    else
      status="취약"
      current_state="syslog-ng 실행 중이나 설정 파일(/etc/syslog-ng/syslog-ng.conf) 없음"
    fi
    ;;

  journald)
    if [[ "$sstate" != "active" ]]; then
      status="취약"
      current_state="systemd-journald 비활성화(로그 미기록 위험)"
      printf "%s\n%s\n" "$status" "$current_state"
      exit 0
    fi

    if check_journald_basic; then
      if [[ "$J_STATE" == "PERSISTENT" ]]; then
        # 가이드의 (r)syslog 기준에 1:1은 아니지만, 로깅은 되고 있음 -> 수동 확인 필요로 보수 처리
        status="수동 확인 필요"
        current_state="systemd-journald 로그 수집 중(영구 저장 /var/log/journal). 가이드의 rsyslog 정책룰(authpriv/cron 등) 충족 여부는 rsyslog 연동 또는 정책 문서로 확인 필요"
      else
        status="취약"
        current_state="systemd-journald 로그 수집은 하나 휘발성 저장(재부팅 시 손실). rsyslog 연동 또는 영구 저장(Storage=persistent) 권고"
      fi
    else
      status="취약"
      current_state="systemd-journald 실행 중이나 로그 조회 불가(journalctl 확인 필요)"
    fi
    ;;

  *)
    status="취약"
    current_state="로깅 서비스 감지 실패(rsyslog/syslog-ng/journald 미확인). syslog 설정 및 서비스 상태 확인 필요"
    ;;
esac

printf "%s\n%s\n" "$status" "$current_state"
exit 0
