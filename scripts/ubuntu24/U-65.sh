#!/bin/bash

################################################################################
# U-65: NTP 및 시각 동기화 설정
# 점검 내용: NTP 및 시각 동기화 설정 여부 점검
# 판단 기준(가이드 취지 반영):
#   양호: 서비스 활성 + 동기화 상태가 실제로 확인됨(chronyc sources / ntpq -pn)
#   취약: 서비스 미설치/비활성 OR 서버 설정 없음 OR 동기화 실패
#   수동 확인 필요: 서비스/설정은 있으나 막 재시작 등으로 동기화 상태가 '미결정(^?)' 또는 애매
#   점검 불가: 상태 확인 명령 부재 등으로 판단 불가
################################################################################

status="양호"
current_state=""

g_result_status=""
g_result_msg=""
g_poll_msg=""

TMP_FILE="/tmp/ntp_check_$$_temp.txt"
trap 'rm -f "$TMP_FILE"' EXIT

strip_comments_and_blanks() {
  sed -e 's/[[:space:]]*#.*$//' -e '/^[[:space:]]*$/d'
}

poll_hint_from_config() {
  local has_minpoll has_maxpoll
  has_minpoll=$(grep -Eiq '\bminpoll\b' && echo "yes" || echo "no")
  has_maxpoll=$(grep -Eiq '\bmaxpoll\b' && echo "yes" || echo "no")

  if [[ "$has_minpoll" == "yes" || "$has_maxpoll" == "yes" ]]; then
    echo "주기옵션(minpoll/maxpoll) 설정 감지"
  else
    echo "주기옵션(minpoll/maxpoll) 명시 없음(기본값 사용 가능)"
  fi
}

detect_ntp_service() {
  if systemctl list-unit-files 2>/dev/null | grep -q "chronyd.service"; then
    systemctl is-active --quiet chronyd 2>/dev/null && echo "chronyd:active" || echo "chronyd:inactive"
    return 0
  fi

  if systemctl list-unit-files 2>/dev/null | grep -q "ntpd.service"; then
    systemctl is-active --quiet ntpd 2>/dev/null && echo "ntpd:active" || echo "ntpd:inactive"
    return 0
  fi

  if systemctl list-unit-files 2>/dev/null | grep -q "systemd-timesyncd.service"; then
    systemctl is-active --quiet systemd-timesyncd 2>/dev/null && echo "systemd-timesyncd:active" || echo "systemd-timesyncd:inactive"
    return 0
  fi

  if pgrep -x chronyd >/dev/null 2>&1; then
    echo "chronyd:active"; return 0
  elif pgrep -x ntpd >/dev/null 2>&1; then
    echo "ntpd:active"; return 0
  elif pgrep -x systemd-timesyncd >/dev/null 2>&1; then
    echo "systemd-timesyncd:active"; return 0
  fi

  echo "none:none"
  return 0
}

check_chrony_config() {
  local config_file="/etc/chrony.conf"
  [[ ! -f "$config_file" && -f "/etc/chrony/chrony.conf" ]] && config_file="/etc/chrony/chrony.conf"

  if [[ ! -f "$config_file" ]]; then
    g_result_status="CONFIG_NOT_FOUND"
    g_result_msg="chronyd 설정 파일 없음"
    return 1
  fi

  local active_config
  active_config="$(cat "$config_file" 2>/dev/null | strip_comments_and_blanks)"

  local ntp_servers
  ntp_servers="$(echo "$active_config" | awk '$1=="server" || $1=="pool" {c++} END{print c+0}')"
  if [[ "$ntp_servers" -eq 0 ]]; then
    g_result_status="NO_SERVER"
    g_result_msg="NTP 서버 설정 없음"
    return 1
  fi

  g_poll_msg="$(echo "$active_config" | poll_hint_from_config)"

  if command -v chronyc >/dev/null 2>&1; then
    local src
    src="$(chronyc sources 2>/dev/null)"

    # ^* : 현재 동기화, ^+ : 후보, ^? : 미결정(재시작 직후 등)
    local star_cnt plus_cnt ques_cnt
    star_cnt="$(echo "$src" | awk '$1 ~ /^\^\*/ {c++} END{print c+0}')"
    plus_cnt="$(echo "$src" | awk '$1 ~ /^\^\+/ {c++} END{print c+0}')"
    ques_cnt="$(echo "$src" | awk '$1 ~ /^\^\?/ {c++} END{print c+0}')"

    local server_list
    server_list="$(echo "$active_config" | awk '$1=="server" || $1=="pool" {print $2}' | head -3 | tr '\n' ',' | sed 's/,$//')"

    if [[ "$star_cnt" -gt 0 || "$plus_cnt" -gt 0 ]]; then
      g_result_status="SYNCED"
      g_result_msg="NTP 동기화 확인됨(chronyc sources ^*/^+ 감지, 설정 ${ntp_servers}개: ${server_list})"
      return 0
    fi

    if [[ "$ques_cnt" -gt 0 ]]; then
      # 재시작 직후 흔함 → 취약 단정 X
      g_result_status="PENDING"
      g_result_msg="동기화 대상 미결정(^?) 상태(서비스 재시작 직후 가능). 설정 ${ntp_servers}개: ${server_list}"
      return 0
    fi

    g_result_status="NOT_SYNCED"
    g_result_msg="NTP 서버 설정되어 있으나 동기화 상태 미확인(chronyc sources에 ^*/^+/^? 없음). 설정 ${ntp_servers}개: ${server_list}"
    return 1
  else
    local server_list
    server_list="$(echo "$active_config" | awk '$1=="server" || $1=="pool" {print $2}' | head -3 | tr '\n' ',' | sed 's/,$//')"
    g_result_status="CONFIG_OK"
    g_result_msg="NTP 서버 설정됨(${ntp_servers}개: ${server_list}), 동기화 상태 미확인(chronyc 없음)"
    return 0
  fi
}

check_ntpd_config() {
  local config_file="/etc/ntp.conf"

  if [[ ! -f "$config_file" ]]; then
    g_result_status="CONFIG_NOT_FOUND"
    g_result_msg="ntpd 설정 파일 없음"
    return 1
  fi

  local active_config
  active_config="$(cat "$config_file" 2>/dev/null | strip_comments_and_blanks)"

  local ntp_servers
  ntp_servers="$(echo "$active_config" | awk '$1=="server" {c++} END{print c+0}')"
  if [[ "$ntp_servers" -eq 0 ]]; then
    g_result_status="NO_SERVER"
    g_result_msg="NTP 서버 설정 없음"
    return 1
  fi

  g_poll_msg="$(echo "$active_config" | poll_hint_from_config)"

  local server_list
  server_list="$(echo "$active_config" | awk '$1=="server" {print $2}' | head -3 | tr '\n' ',' | sed 's/,$//')"

  if command -v ntpq >/dev/null 2>&1; then
    local peer_status
    peer_status="$(ntpq -pn 2>/dev/null)"

    # 일부 구형 출력에서 기호가 IP/호스트와 붙을 수 있으니 "라인 전체"에서 ^\* 또는 ^\+를 찾는다.
    if echo "$peer_status" | grep -Eq '^[[:space:]]*[\*\+]'; then
      g_result_status="SYNCED"
      g_result_msg="NTP 동기화 확인됨(ntpq -pn에서 */+ 감지, 설정 ${ntp_servers}개: ${server_list})"
      return 0
    else
      g_result_status="NOT_SYNCED"
      g_result_msg="NTP 서버 설정되어 있으나 동기화 상태 미확인(ntpq -pn에 */+ 없음). 설정 ${ntp_servers}개: ${server_list}"
      return 1
    fi
  else
    g_result_status="CONFIG_OK"
    g_result_msg="NTP 서버 설정됨(${ntp_servers}개: ${server_list}), 동기화 상태 미확인(ntpq 없음)"
    return 0
  fi
}

check_timesyncd_config() {
  if ! command -v timedatectl >/dev/null 2>&1; then
    g_result_status="CONFIG_OK"
    g_result_msg="timesyncd 동기화 상태 미확인(timedatectl 없음)"
    return 0
  fi

  local timesync_status
  timesync_status="$(timedatectl status 2>/dev/null)"

  if echo "$timesync_status" | grep -q "System clock synchronized: yes"; then
    g_result_status="SYNCED"
    g_result_msg="시각 동기화 확인됨(System clock synchronized: yes)"
    g_poll_msg="주기옵션(minpoll/maxpoll) 확인 불가(timesyncd는 별도 메커니즘)"
    return 0
  else
    g_result_status="NOT_SYNCED"
    g_result_msg="시각 동기화 미확인(System clock synchronized != yes)"
    return 1
  fi
}

# ----------------------------- 메인 -----------------------------
ntp_detection="$(detect_ntp_service)"
service_type="$(echo "$ntp_detection" | cut -d: -f1)"
service_state="$(echo "$ntp_detection" | cut -d: -f2)"

case "$service_type" in
  chronyd)
    if [[ "$service_state" = "active" ]]; then
      check_chrony_config
      case "$g_result_status" in
        SYNCED)
          status="양호"
          current_state="chronyd 서비스 실행 중, ${g_result_msg} / ${g_poll_msg}"
          ;;
        PENDING)
          status="수동 확인 필요"
          current_state="chronyd 서비스 실행 중, ${g_result_msg} (서비스 시작 후 1~2분 뒤 재점검 권고) / ${g_poll_msg}"
          ;;
        CONFIG_OK)
          status="점검 불가"
          current_state="chronyd 서비스 실행 중, ${g_result_msg} / ${g_poll_msg}"
          ;;
        NOT_SYNCED|NO_SERVER)
          status="취약"
          current_state="chronyd 실행 중이나 ${g_result_msg} / ${g_poll_msg}"
          ;;
        CONFIG_NOT_FOUND)
          status="점검 불가"
          current_state="chronyd 실행 중이나 ${g_result_msg}"
          ;;
      esac
    else
      status="취약"
      current_state="chronyd 설치되어 있으나 비활성화 상태"
    fi
    ;;

  ntpd)
    if [[ "$service_state" = "active" ]]; then
      check_ntpd_config
      case "$g_result_status" in
        SYNCED)
          status="양호"
          current_state="ntpd 서비스 실행 중, ${g_result_msg} / ${g_poll_msg}"
          ;;
        CONFIG_OK)
          status="점검 불가"
          current_state="ntpd 서비스 실행 중, ${g_result_msg} / ${g_poll_msg}"
          ;;
        NOT_SYNCED|NO_SERVER)
          status="취약"
          current_state="ntpd 실행 중이나 ${g_result_msg} / ${g_poll_msg}"
          ;;
        CONFIG_NOT_FOUND)
          status="점검 불가"
          current_state="ntpd 실행 중이나 ${g_result_msg}"
          ;;
      esac
    else
      status="취약"
      current_state="ntpd 설치되어 있으나 비활성화 상태"
    fi
    ;;

  systemd-timesyncd)
    if [[ "$service_state" = "active" ]]; then
      check_timesyncd_config
      case "$g_result_status" in
        SYNCED)
          status="양호"
          current_state="systemd-timesyncd 서비스 실행 중, ${g_result_msg} / ${g_poll_msg}"
          ;;
        CONFIG_OK)
          status="점검 불가"
          current_state="systemd-timesyncd 서비스 실행 중, ${g_result_msg}"
          ;;
        NOT_SYNCED)
          status="취약"
          current_state="systemd-timesyncd 실행 중이나 ${g_result_msg}"
          ;;
      esac
    else
      status="취약"
      current_state="systemd-timesyncd 설치되어 있으나 비활성화 상태"
    fi
    ;;

  none)
    status="취약"
    current_state="NTP 서비스가 설치 또는 실행되지 않음 (chronyd, ntpd, systemd-timesyncd 모두 없음)"
    ;;
esac

printf "%s\n%s\n" "$status" "$current_state"
exit 0
