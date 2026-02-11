#!/bin/bash

################################################################################
# KISA 취약점 분석: U-28 (상) - Linux
# 항목명: 접속 IP 및 포트 제한
#
# 판정(권장):
#  - 양호: TCP Wrapper 또는 방화벽(iptables/firewalld/ufw) 중 하나라도
#          "특정 IP(ANY 제외) + 특정 포트" 제한 정책이 확인되는 경우
#  - 취약: 위 조건이 없거나, firewalld 서비스가 꺼져 접근제어가 무력화된 경우
#  - 점검 불가: 필요한 명령 실행이 불가하여 판단 자체가 불가능한 경우
################################################################################

status="취약"
current_state="접속 IP 및 포트 제한 정책이 확인되지 않았습니다."

ALLOW_FILE="/etc/hosts.allow"
DENY_FILE="/etc/hosts.deny"

has_cmd() { command -v "$1" >/dev/null 2>&1; }

# -----------------------------
# TCP Wrapper
# -----------------------------
tcpwrapper_has_deny_all_all() {
  [[ -f "$DENY_FILE" ]] || return 1
  grep -vE '^[[:space:]]*#' "$DENY_FILE" 2>/dev/null \
    | grep -vE '^[[:space:]]*$' \
    | grep -qiE '^[[:space:]]*ALL[[:space:]]*:[[:space:]]*ALL[[:space:]]*$'
}

tcpwrapper_has_allow_rule() {
  [[ -f "$ALLOW_FILE" ]] || return 1
  local content
  content="$(grep -vE '^[[:space:]]*#' "$ALLOW_FILE" 2>/dev/null | grep -vE '^[[:space:]]*$')"
  [[ -n "$content" ]] || return 1

  # "daemon : clients" 또는 "daemon clients"(공백/탭) 허용
  echo "$content" | grep -qE '^[[:space:]]*[^[:space:]:]+([[:space:]]*:[[:space:]]*|[[:space:]]+).+'
}

tcpwrapper_is_configured() {
  tcpwrapper_has_deny_all_all || return 1
  tcpwrapper_has_allow_rule   || return 1
  return 0
}

# -----------------------------
# iptables
# -----------------------------
iptables_input_policy() {
  iptables -S 2>/dev/null | awk '$1=="-P" && $2=="INPUT" {print $3; exit}'
}

# "특정 IP" 판정: 0.0.0.0/0, any/anywhere 성격은 제외
iptables_has_specific_ip_port_rule() {
  local rules
  rules="$(iptables -S INPUT 2>/dev/null)" || return 1

  # 1) "anywhere"류(-s 미사용) 제외: -s 가 반드시 있어야 함
  # 2) -s 0.0.0.0/0 (모두 허용) 제외
  # 3) -s <IPv4 또는 CIDR> + --dport + -j(ACCEPT/DROP/REJECT) 조합
  echo "$rules" \
    | grep -E -- '-s[[:space:]]+[0-9]{1,3}(\.[0-9]{1,3}){3}(/([0-9]|[1-2][0-9]|3[0-2]))?' \
    | grep -vE -- '-s[[:space:]]+0\.0\.0\.0/0' \
    | grep -E -- '--dport[[:space:]]+[0-9]+' \
    | grep -E -- '-j[[:space:]]+(ACCEPT|DROP|REJECT)' >/dev/null 2>&1
}

iptables_is_configured() {
  has_cmd iptables || return 2
  iptables -S >/dev/null 2>&1 || return 3

  local pol
  pol="$(iptables_input_policy)"

  # 정책을 못 읽으면 룰 기반으로만 판단
  if [[ -z "$pol" ]]; then
    iptables_has_specific_ip_port_rule && return 0
    return 1
  fi

  # 기본 정책 DROP/REJECT는 "기본 차단"이므로 접근제어로 인정(실습/실무 둘 다 설득력)
  if [[ "$pol" == "DROP" || "$pol" == "REJECT" ]]; then
    return 0
  fi

  # 기본 정책 ACCEPT면 특정 IP+PORT 제한 룰이 있어야 양호
  if [[ "$pol" == "ACCEPT" ]]; then
    iptables_has_specific_ip_port_rule && return 0
    return 1
  fi

  iptables_has_specific_ip_port_rule && return 0
  return 1
}

# -----------------------------
# firewalld
# -----------------------------
firewalld_state() { firewall-cmd --state 2>/dev/null; }

# active rich-rule 기반
firewalld_has_rich_ip_port_rule_active() {
  firewall-cmd --list-all 2>/dev/null \
    | grep -iE 'rich rules:' -A 200 \
    | grep -iE 'source[[:space:]]+address=' \
    | grep -iE 'port[[:space:]]+port=' \
    | grep -iE '(accept|reject|drop)' >/dev/null 2>&1
}

# zone 기반(추가 보강):
# - list-all 출력에 sources(대역) 존재 AND ports 또는 services에 뭔가 존재하면
#   => "특정 source + 특정 port/service" 제한 구성 가능성이 높다고 판단
#   (과제에서 더 엄격히 가고 싶으면 'ports'만 인정하도록 바꿀 수 있음)
firewalld_has_zone_source_and_port_or_service_active() {
  local out
  out="$(firewall-cmd --list-all 2>/dev/null)" || return 1

  echo "$out" | grep -qE '^sources:[[:space:]]+.+$' || return 1
  # ports: 22/tcp 같은 직접 포트 지정
  if echo "$out" | grep -qE '^ports:[[:space:]]+.+$'; then
    return 0
  fi
  # services: ssh 같은 서비스 기반(내부적으로 포트 매핑)
  if echo "$out" | grep -qE '^services:[[:space:]]+.+$'; then
    return 0
  fi
  return 1
}

# permanent도 동일 논리(단, 현재 적용 X)
firewalld_has_any_restrictive_permanent() {
  # rich rule
  firewall-cmd --permanent --list-all 2>/dev/null \
    | grep -iE 'rich rules:' -A 200 \
    | grep -iE 'source[[:space:]]+address=' \
    | grep -iE 'port[[:space:]]+port=' \
    | grep -iE '(accept|reject|drop)' >/dev/null 2>&1 && return 0

  # zone 방식
  local out
  out="$(firewall-cmd --permanent --list-all 2>/dev/null)" || return 1
  echo "$out" | grep -qE '^sources:[[:space:]]+.+$' || return 1
  (echo "$out" | grep -qE '^ports:[[:space:]]+.+$' || echo "$out" | grep -qE '^services:[[:space:]]+.+$') || return 1
  return 0
}

firewalld_check() {
  # 0=양호 근거(활성 규칙 존재), 1=규칙 없음, 3=명령/권한 문제, 4=서비스 꺼짐(무력화 신호)
  has_cmd firewall-cmd || return 2

  local st
  st="$(firewalld_state)"
  if [[ -z "$st" ]]; then
    return 3
  fi

  if [[ "$st" == "running" ]]; then
    firewalld_has_rich_ip_port_rule_active && return 0
    firewalld_has_zone_source_and_port_or_service_active && return 0
    return 1
  else
    # 서비스 꺼짐 = 무력화 가능 → 취약 처리(명확 로직)
    # 설정이 있더라도 적용은 X
    firewalld_has_any_restrictive_permanent >/dev/null 2>&1
    return 4
  fi
}

# -----------------------------
# ufw
# -----------------------------
ufw_has_ip_port_rule() {
  ufw status numbered 2>/dev/null \
    | grep -iE '(allow|deny|reject)' \
    | grep -iE '([0-9]{1,3}\.){3}[0-9]{1,3}' \
    | grep -iE '(^|\s)([0-9]{1,5})(/tcp|/udp)?(\s|$)|port[[:space:]]+[0-9]+' >/dev/null 2>&1
}

ufw_is_configured() {
  has_cmd ufw || return 2
  ufw status numbered >/dev/null 2>&1 || return 3
  ufw_has_ip_port_rule && return 0
  return 1
}

# -----------------------------
# 최종 판정
# -----------------------------
evidence=()
blocked_checks=0
firewalld_disabled=0

if tcpwrapper_is_configured; then
  evidence+=("TCP Wrapper(deny=ALL:ALL + allow 규칙)")
fi

iptables_is_configured
rc=$?
if [[ $rc -eq 0 ]]; then
  evidence+=("iptables(특정 IP+PORT 제한 또는 INPUT 기본차단)")
elif [[ $rc -eq 3 ]]; then
  blocked_checks=$((blocked_checks+1))
fi

firewalld_check
rc=$?
if [[ $rc -eq 0 ]]; then
  evidence+=("firewalld(active: rich rule 또는 zone+source+port/service)")
elif [[ $rc -eq 3 ]]; then
  blocked_checks=$((blocked_checks+1))
elif [[ $rc -eq 4 ]]; then
  firewalld_disabled=1
fi

ufw_is_configured
rc=$?
if [[ $rc -eq 0 ]]; then
  evidence+=("ufw(IP+PORT 제한 규칙)")
elif [[ $rc -eq 3 ]]; then
  blocked_checks=$((blocked_checks+1))
fi

if (( firewalld_disabled == 1 )); then
  status="취약"
  current_state="firewalld 서비스가 비활성 상태입니다(방화벽 무력화 가능). 실행/활성화 여부 점검이 필요합니다."
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

if (( ${#evidence[@]} > 0 )); then
  status="양호"
  current_state="접속 IP 및 포트 제한 정책 확인: ${evidence[*]}"
else
  if (( blocked_checks > 0 )); then
    status="점검 불가"
    current_state="점검 명령 실행이 불가하여 접근제어 설정을 판단할 수 없습니다(권한/환경 제한)."
  else
    status="취약"
    current_state="TCP Wrapper 및 방화벽(iptables/firewalld/ufw)에 허용된 특정 IP 주소 및 포트 제한 설정이 존재하지 않습니다."
  fi
fi

printf "%s\n%s\n" "$status" "$current_state"
exit 0