#!/bin/bash

################################################################################
# KISA 취약점 분석: U-47 (Rocky 9)
# 항목명: 스팸 메일 릴레이 제한
# 점검 내용: 메일 서버의 스팸 메일 릴레이(Open Relay) 제한 여부 점검
# 판단 기준:
#   양호: 메일 릴레이 제한이 설정된 경우#!/bin/bash

################################################################################
# KISA 취약점 분석: U-47 (Rocky 9)
# 항목명: 스팸 메일 릴레이 제한
# 점검 내용: 메일 서버의 스팸 메일 릴레이(Open Relay) 제한 여부 점검
# 판단 기준:
#   양호: 메일 릴레이 제한이 설정된 경우
#   취약: 메일 릴레이 제한이 설정되지 않은 경우
# 위험도: 상
################################################################################

status="양호"
current_state="메일 서비스 미사용(Open Relay 해당 없음)으로 판단"

used_any=false
vuln_reasons=()
manual_reasons=()
fail_reasons=()

# -----------------------------
# 공통 유틸
# -----------------------------
is_active() {
  command -v systemctl >/dev/null 2>&1 || return 1
  systemctl is-active --quiet "$1" 2>/dev/null
}

proc_running() {
  local pat="$1"
  ps -ef 2>/dev/null | grep -E "$pat" >/dev/null 2>&1
}

# "전체 허용"처럼 보이는 패턴(보수적으로 수동 확인/취약 후보)
looks_too_broad() {
  local v="$1"
  echo "$v" | grep -Eiq '(^|[[:space:],])(\*|0\.0\.0\.0/0|::/0)([[:space:],]|$)'
}

# -----------------------------
# 1) Sendmail 점검
#   - 기준서 취지: promiscuous_relay(릴레이 허용) 사용 금지,
#     access_db 기반 RELAY/REJECT(또는 sendmail.cf의 relaying denied 룰)로 제한 확인
# -----------------------------
sendmail_cf="/etc/mail/sendmail.cf"
sendmail_mc="/etc/mail/sendmail.mc"
sendmail_access="/etc/mail/access"
sendmail_access_db="/etc/mail/access.db"

sendmail_used=false
if is_active "sendmail.service" || proc_running '[s]endmail'; then
  sendmail_used=true
  used_any=true

  # 1) 명시적 취약: promiscuous_relay 활성
  #    sendmail.mc에 FEATURE(`promiscuous_relay') 또는 PROMISCUOUS_RELAY 등이 있으면 취약 처리
  if [[ -f "$sendmail_mc" ]]; then
    if grep -Eiv '^[[:space:]]*dnl|^[[:space:]]*#' "$sendmail_mc" 2>/dev/null | \
       grep -Eiq 'promiscuous_relay|PROMISCUOUS_RELAY'; then
      vuln_reasons+=("Sendmail: promiscuous_relay 설정 존재(sendmail.mc)")
    fi
  else
    # mc가 없을 수 있으므로 cf/access 기반으로도 판단
    manual_reasons+=("Sendmail: sendmail.mc 미존재(릴레이 제한 근거 확인이 제한될 수 있음)")
  fi

  # 2) 릴레이 제한 근거 탐색 (양호 근거)
  sendmail_has_relay_control=false
  sendmail_accessdb_enabled=false

  # sendmail.mc에 FEATURE(`access_db') 활성 여부 확인(주석 제외)
  if [[ -f "$sendmail_mc" ]]; then
    if grep -Eiv '^[[:space:]]*dnl|^[[:space:]]*#' "$sendmail_mc" 2>/dev/null | \
       grep -Eiq 'FEATURE\(`access_db'\''\)'; then
      sendmail_accessdb_enabled=true
    fi
  fi

  # access_db 기반 근거(권장):
  #  - access 파일에 정책(RELAY/REJECT/DISCARD/OK) 존재
  #  - FEATURE(`access_db') 활성
  #  - access.db 존재
  if [[ -f "$sendmail_access" ]]; then
    if grep -Eiv '^[[:space:]]*#' "$sendmail_access" 2>/dev/null | \
       grep -Eiq '(^|[[:space:]])(RELAY|REJECT|DISCARD|OK)([[:space:]]|$)'; then
      if [[ "$sendmail_accessdb_enabled" == true ]] && [[ -f "$sendmail_access_db" ]]; then
        sendmail_has_relay_control=true
      else
        manual_reasons+=("Sendmail: access 정책은 있으나 access_db 미활성 또는 access.db 미존재(sendmail.mc/access.db 확인 필요)")
      fi
    fi
  fi

  # sendmail.cf 기반: "Relaying denied" 룰/문구 존재 여부(보조)
  # (있으면 근거로 인정하되, 없다고 해서 곧장 취약으로 몰기보단 access_db 근거를 우선 권장)
  if [[ -f "$sendmail_cf" ]]; then
    if grep -Eiq 'Relaying denied|550[[:space:]]+Relaying denied|reject.*relay' "$sendmail_cf" 2>/dev/null; then
      sendmail_has_relay_control=true
    fi
  else
    fail_reasons+=("Sendmail 사용 중이나 ${sendmail_cf} 미존재")
  fi

  # 3) 최종: promiscuous_relay가 없고 릴레이 제한 근거도 없으면 취약(기준서 취지)
  if [[ "${#vuln_reasons[@]}" -eq 0 ]]; then
    if [[ "$sendmail_has_relay_control" == false ]]; then
      vuln_reasons+=("Sendmail: 릴레이 제한 설정 근거 미확인(sendmail.cf/access_db)")
    fi
  fi
fi

# -----------------------------
# 2) Postfix 점검
#   - 기준서 취지: 릴레이 제한(reject_unauth_destination 등) 확인
# -----------------------------
postfix_used=false
if is_active "postfix.service" || proc_running '[p]ostfix/(master|pickup|qmgr)'; then
  postfix_used=true
  used_any=true

  if ! command -v postconf >/dev/null 2>&1; then
    fail_reasons+=("Postfix 사용 중이나 postconf 미존재")
  else
    # 기본 포함(postconf <param>)으로 restrictions 확인 (postconf -n만 보면 오탐/수동 남발 가능)
    srr="$(postconf smtpd_recipient_restrictions 2>/dev/null | awk -F= '{print $2}' | tr -d '\n' | tr -s ' ' | sed 's/^ *//;s/ *$//')"
    srl="$(postconf smtpd_relay_restrictions 2>/dev/null    | awk -F= '{print $2}' | tr -d '\n' | tr -s ' ' | sed 's/^ *//;s/ *$//')"

    # 둘 중 하나라도 reject_unauth_destination 포함이면 제한 설정 근거로 인정
    if echo "${srr} ${srl}" | grep -Eiq '(^|[[:space:],])reject_unauth_destination([[:space:],]|$)'; then
      : # 양호 근거
    else
      vuln_reasons+=("Postfix: reject_unauth_destination 미확인(smtpd_recipient_restrictions/smtpd_relay_restrictions)")
    fi

    # mynetworks 과도 허용 여부(수동 확인 필요로 처리) - 기본 포함 값으로 확인
    mynet="$(postconf mynetworks 2>/dev/null | awk -F= '{print $2}' | tr -s ' ' | sed 's/^ *//;s/ *$//')"
    if [[ -n "$mynet" ]] && looks_too_broad "$mynet"; then
      manual_reasons+=("Postfix: mynetworks 허용 범위 과다 가능성(mynetworks=${mynet})")
    fi
  fi
fi

# -----------------------------
# 3) Exim 점검
#   - 기준서 취지: relay_from_hosts 정의 + ACL에서 relay_from_hosts를 사용해 릴레이 제어
# -----------------------------
exim_used=false
exim_conf_candidates=(/etc/exim/exim.conf /etc/exim4/exim4.conf /etc/exim4/exim4.conf.template)

find_exim_conf() {
  for p in "${exim_conf_candidates[@]}"; do
    [[ -f "$p" ]] && { echo "$p"; return 0; }
  done
  return 1
}

if is_active "exim.service" || proc_running '[e]xim'; then
  exim_used=true
  used_any=true

  exim_conf="$(find_exim_conf || true)"
  if [[ -z "$exim_conf" ]]; then
    fail_reasons+=("Exim 사용 중이나 exim.conf 미존재(후보 경로: ${exim_conf_candidates[*]})")
  else
    # 주석 제외 텍스트
    exim_txt="$(grep -Eiv '^[[:space:]]*#' "$exim_conf" 2>/dev/null)"

    # relay_from_hosts 정의 여부(기본은 127.0.0.1만 허용이 흔함)
    if ! echo "$exim_txt" | grep -Eiq '^[[:space:]]*relay_from_hosts[[:space:]]*='; then
      vuln_reasons+=("Exim: relay_from_hosts 정의 미확인(${exim_conf})")
    else
      # 정의는 있으나 너무 넓으면 수동 확인 필요(정책에 따라 취약으로 볼 수도 있어 보수적으로 수동)
      rf="$(echo "$exim_txt" | awk -F= 'tolower($1) ~ /^[[:space:]]*relay_from_hosts[[:space:]]*$/ {print $2}' | head -n 1 | tr -s ' ' | sed 's/^ *//;s/ *$//')"
      if [[ -n "$rf" ]] && looks_too_broad "$rf"; then
        manual_reasons+=("Exim: relay_from_hosts 허용 범위 과다 가능성(relay_from_hosts=${rf})")
      fi
    fi

    # ACL에서 relay_from_hosts를 실제로 사용해 릴레이 제어하는지 확인(휴리스틱)
    # accept hosts = +relay_from_hosts / deny !hosts = +relay_from_hosts 등 패턴 탐색
    if ! echo "$exim_txt" | grep -Eiq '(accept|deny)[[:space:]].*(hosts[[:space:]]*=|host[[:space:]]*=).*(\+relay_from_hosts|relay_from_hosts)'; then
      manual_reasons+=("Exim: ACL에서 relay_from_hosts 적용 근거 미확인(${exim_conf})")
    fi
  fi
fi

# -----------------------------
# 4) 최종 판정
# -----------------------------
if [[ "$used_any" == false ]]; then
  status="양호"
  current_state="메일 서비스 미사용(Open Relay 해당 없음)"

elif (( ${#fail_reasons[@]} > 0 )); then
  status="점검 불가"
  current_state="$(printf "%s; " "${fail_reasons[@]}")"

elif (( ${#vuln_reasons[@]} > 0 )); then
  status="취약"
  # 취약이 있으면 취약을 우선 출력(수동 확인은 부가로 뒤에 붙임)
  if (( ${#manual_reasons[@]} > 0 )); then
    current_state="$(printf "%s; " "${vuln_reasons[@]}") 수동 확인: $(printf "%s; " "${manual_reasons[@]}")"
  else
    current_state="$(printf "%s; " "${vuln_reasons[@]}")"
  fi

elif (( ${#manual_reasons[@]} > 0 )); then
  status="수동 확인 필요"
  current_state="$(printf "%s; " "${manual_reasons[@]}")"

else
  status="양호"
  current_state="메일 서비스 사용 중이며 스팸 메일 릴레이 제한 설정 근거 확인됨"
fi

printf "%s\n%s\n" "$status" "$current_state"

#   취약: 메일 릴레이 제한이 설정되지 않은 경우
# 위험도: 상
################################################################################

status="양호"
current_state="메일 서비스 미사용(Open Relay 해당 없음)으로 판단"

used_any=false
vuln_reasons=()
manual_reasons=()
fail_reasons=()

# -----------------------------
# 공통 유틸
# -----------------------------
is_active() {
  command -v systemctl >/dev/null 2>&1 || return 1
  systemctl is-active --quiet "$1" 2>/dev/null
}

proc_running() {
  local pat="$1"
  ps -ef 2>/dev/null | grep -E "$pat" >/dev/null 2>&1
}

# "전체 허용"처럼 보이는 패턴(보수적으로 수동 확인/취약 후보)
looks_too_broad() {
  local v="$1"
  echo "$v" | grep -Eiq '(^|[[:space:],])(\*|0\.0\.0\.0/0|::/0)([[:space:],]|$)'
}

# -----------------------------
# 1) Sendmail 점검
#   - 기준서 취지: promiscuous_relay(릴레이 허용) 사용 금지,
#     access 기반 RELAY/REJECT 또는 sendmail.cf의 relaying denied 룰로 제한 확인
# -----------------------------
sendmail_cf="/etc/mail/sendmail.cf"
sendmail_mc="/etc/mail/sendmail.mc"
sendmail_access="/etc/mail/access"

sendmail_used=false
if is_active "sendmail.service" || proc_running '[s]endmail'; then
  sendmail_used=true
  used_any=true

  # 1) 명시적 취약: promiscuous_relay 활성
  #    sendmail.mc에 FEATURE(`promiscuous_relay') 또는 PROMISCUOUS_RELAY 등이 있으면 취약 처리
  if [[ -f "$sendmail_mc" ]]; then
    if grep -Eiv '^[[:space:]]*dnl|^[[:space:]]*#' "$sendmail_mc" 2>/dev/null | \
       grep -Eiq 'promiscuous_relay|PROMISCUOUS_RELAY'; then
      vuln_reasons+=("Sendmail: promiscuous_relay 설정 존재(sendmail.mc)")
    fi
  else
    # mc가 없을 수 있으므로 cf/access 기반으로도 판단
    manual_reasons+=("Sendmail: sendmail.mc 미존재(릴레이 제한 근거 확인이 제한될 수 있음)")
  fi

  # 2) 릴레이 제한 근거 탐색 (양호 근거)
  sendmail_has_relay_control=false

  # access 파일 기반: RELAY/REJECT/DISCARD 등의 정책이 있으면 제한 설정 근거로 인정(보수적)
  if [[ -f "$sendmail_access" ]]; then
    if grep -Eiv '^[[:space:]]*#' "$sendmail_access" 2>/dev/null | \
       grep -Eiq '(^|[[:space:]])(RELAY|REJECT|DISCARD|OK)([[:space:]]|$)'; then
      sendmail_has_relay_control=true
    fi
  fi

  # sendmail.cf 기반: "Relaying denied" 룰/문구 존재 여부(보조)
  if [[ -f "$sendmail_cf" ]]; then
    if grep -Eiq 'Relaying denied|550[[:space:]]+Relaying denied|reject.*relay' "$sendmail_cf" 2>/dev/null; then
      sendmail_has_relay_control=true
    fi
  else
    fail_reasons+=("Sendmail 사용 중이나 ${sendmail_cf} 미존재")
  fi

  # 3) 최종: 취약 근거가 없고 릴레이 제한 근거도 없으면 취약(기준서 취지)
  if [[ "${#vuln_reasons[@]}" -eq 0 ]]; then
    if [[ "$sendmail_has_relay_control" == false ]]; then
      vuln_reasons+=("Sendmail: 릴레이 제한 설정 근거 미확인(sendmail.cf/access)")
    fi
  fi
fi

# -----------------------------
# 2) Postfix 점검
#   - 기준서 취지: main.cf의 mynetworks/릴레이 제한(reject_unauth_destination 등) 확인
# -----------------------------
postfix_used=false
if is_active "postfix.service" || proc_running '[p]ostfix/(master|pickup|qmgr)'; then
  postfix_used=true
  used_any=true

  if ! command -v postconf >/dev/null 2>&1; then
    fail_reasons+=("Postfix 사용 중이나 postconf 미존재")
  else
    # 활성 설정만(-n) 확인: 기본값 혼동 줄임
    # (환경에 따라 -n이 비어있을 수 있어도, mail relay 제한은 보통 명시됨)
    pc="$(postconf -n 2>/dev/null)"

    # restrictions 항목에서 reject_unauth_destination 존재 여부 확인
    # (smtpd_recipient_restrictions 또는 smtpd_relay_restrictions 어느 쪽이든 포함되면 통과)
    if echo "$pc" | grep -Eiq '^smtpd_(recipient|relay)_restrictions[[:space:]]*='; then
      if ! echo "$pc" | grep -Eiq '^smtpd_(recipient|relay)_restrictions[[:space:]]*=.*reject_unauth_destination'; then
        vuln_reasons+=("Postfix: reject_unauth_destination 미설정(smtpd_*_restrictions)")
      fi
    else
      # restrictions 자체가 안 보이면 취약 후보(기본값일 수 있으나 기준서 관점에선 근거 부족)
      manual_reasons+=("Postfix: smtpd_*_restrictions 미확인(postconf -n 기준) — main.cf 확인 권장")
    fi

    # mynetworks 과도 허용 여부(수동 확인 필요로 처리)
    mynet="$(echo "$pc" | awk -F= '/^mynetworks[[:space:]]*=/ {print $2}' | tr -s ' ' | sed 's/^ *//;s/ *$//')"
    if [[ -n "$mynet" ]] && looks_too_broad "$mynet"; then
      manual_reasons+=("Postfix: mynetworks 허용 범위 과다 가능성(mynetworks=${mynet})")
    fi
  fi
fi

# -----------------------------
# 3) Exim 점검
#   - 기준서 취지: relay_from_hosts 정의 + ACL에서 relay_from_hosts를 사용해 릴레이 제어
# -----------------------------
exim_used=false
exim_conf_candidates=(/etc/exim/exim.conf /etc/exim4/exim4.conf /etc/exim4/exim4.conf.template)

find_exim_conf() {
  for p in "${exim_conf_candidates[@]}"; do
    [[ -f "$p" ]] && { echo "$p"; return 0; }
  done
  return 1
}

if is_active "exim.service" || proc_running '[e]xim'; then
  exim_used=true
  used_any=true

  exim_conf="$(find_exim_conf || true)"
  if [[ -z "$exim_conf" ]]; then
    fail_reasons+=("Exim 사용 중이나 exim.conf 미존재(후보 경로: ${exim_conf_candidates[*]})")
  else
    # 주석 제외 텍스트
    exim_txt="$(grep -Eiv '^[[:space:]]*#' "$exim_conf" 2>/dev/null)"

    # relay_from_hosts 정의 여부(기본은 127.0.0.1만 허용이 흔함)
    if ! echo "$exim_txt" | grep -Eiq '^[[:space:]]*relay_from_hosts[[:space:]]*='; then
      vuln_reasons+=("Exim: relay_from_hosts 정의 미확인(${exim_conf})")
    else
      # 정의는 있으나 너무 넓으면 수동 확인 필요(정책에 따라 취약으로 볼 수도 있어 보수적으로 수동)
      rf="$(echo "$exim_txt" | awk -F= 'tolower($1) ~ /^[[:space:]]*relay_from_hosts[[:space:]]*$/ {print $2}' | head -n 1 | tr -s ' ' | sed 's/^ *//;s/ *$//')"
      if [[ -n "$rf" ]] && looks_too_broad "$rf"; then
        manual_reasons+=("Exim: relay_from_hosts 허용 범위 과다 가능성(relay_from_hosts=${rf})")
      fi
    fi

    # ACL에서 relay_from_hosts를 실제로 사용해 릴레이 제어하는지 확인(휴리스틱)
    # accept hosts = +relay_from_hosts / deny !hosts = +relay_from_hosts 등 패턴 탐색
    if ! echo "$exim_txt" | grep -Eiq '(accept|deny)[[:space:]].*(hosts[[:space:]]*=|host[[:space:]]*=).*(\+relay_from_hosts|relay_from_hosts)'; then
      manual_reasons+=("Exim: ACL에서 relay_from_hosts 적용 근거 미확인(${exim_conf})")
    fi
  fi
fi

# -----------------------------
# 4) 최종 판정
# -----------------------------
if [[ "$used_any" == false ]]; then
  status="양호"
  current_state="메일 서비스 미사용(Open Relay 해당 없음)"

elif (( ${#fail_reasons[@]} > 0 )); then
  status="점검 불가"
  current_state="$(printf "%s; " "${fail_reasons[@]}")"

elif (( ${#vuln_reasons[@]} > 0 )); then
  status="취약"
  # 취약이 있으면 취약을 우선 출력(수동 확인은 부가로 뒤에 붙임)
  if (( ${#manual_reasons[@]} > 0 )); then
    current_state="$(printf "%s; " "${vuln_reasons[@]}") 수동 확인: $(printf "%s; " "${manual_reasons[@]}")"
  else
    current_state="$(printf "%s; " "${vuln_reasons[@]}")"
  fi

elif (( ${#manual_reasons[@]} > 0 )); then
  status="수동 확인 필요"
  current_state="$(printf "%s; " "${manual_reasons[@]}")"

else
  status="양호"
  current_state="메일 서비스 사용 중이며 스팸 메일 릴레이 제한 설정 근거 확인됨"
fi

printf "%s\n%s\n" "$status" "$current_state"
