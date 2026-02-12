#!/bin/bash

################################################################################
# KISA 취약점 분석: U-51 (Ubuntu 24 전용) 
# 항목명: DNS 서비스의 취약한 동적 업데이트 설정 금지
# 점검 내용: DNS 서비스의 취약한 동적 업데이트 설정 여부 점검
# 판단 기준:
#   양호: DNS 서비스의 동적 업데이트 기능이 비활성화되었거나,
#         활성화 시 적절한 접근통제를 수행하고 있는 경우
#   취약: DNS 서비스의 동적 업데이트 기능이 활성화 중이며
#         적절한 접근통제를 수행하고 있지 않은 경우
################################################################################

status="양호"
current_state="DNS(BIND) 서비스 미사용(N/A)"

used_any=false
master_zones=0
vuln_zones=0
manual_zones=0
vuln_reasons=()
manual_reasons=()

# -----------------------------
# 1. 서비스 활성화 여부 확인 (Ubuntu: bind9.service)
# -----------------------------
is_active() {
  command -v systemctl >/dev/null 2>&1 || return 1
  systemctl is-active --quiet "$1" 2>/dev/null
}
is_enabled() {
  command -v systemctl >/dev/null 2>&1 || return 1
  systemctl is-enabled --quiet "$1" 2>/dev/null
}

if is_active "bind9.service" || is_enabled "bind9.service" || \
   is_active "named.service" || is_enabled "named.service"; then
  used_any=true
fi

if [[ "$used_any" == false ]]; then
  printf "%s\n%s\n" "양호" "DNS(BIND) 서비스 미사용"
  exit 0
fi

# -----------------------------
# 2. 설정 파일 접근성 확인 (Ubuntu: /etc/bind/named.conf)
# -----------------------------
NAMED_CONF=""
if [[ -f "/etc/bind/named.conf" ]]; then
  NAMED_CONF="/etc/bind/named.conf"
elif [[ -f "/etc/named.conf" ]]; then
  NAMED_CONF="/etc/named.conf"
else
  # 서비스는 사용 중인데 설정 파일 경로를 못 찾음 -> 점검 불가가 맞음(미사용 간주 금지)
  printf "%s\n%s\n" "점검 불가" "BIND 사용 중이나 설정 파일을 찾을 수 없음(/etc/bind/named.conf, /etc/named.conf)"
  exit 0
fi

if [[ ! -r "$NAMED_CONF" ]]; then
  printf "%s\n%s\n" "점검 불가" "설정 파일($NAMED_CONF) 읽기 권한 없음 - root(sudo)로 실행 필요"
  exit 0
fi

# -----------------------------
# 3. 설정 로드
# -----------------------------
conf_text=""

# named-checkconf -p 우선 (가능하면 include 체인까지 반영되어 정확)
if command -v named-checkconf >/dev/null 2>&1; then
  conf_text="$(named-checkconf -p 2>/dev/null)"
fi

# fallback: 설정 파일 원문
[[ -z "$conf_text" ]] && conf_text="$(cat "$NAMED_CONF" 2>/dev/null)"

if [[ -z "$conf_text" ]]; then
  printf "%s\n%s\n" "점검 불가" "설정 파일 내용을 읽을 수 없음($NAMED_CONF)"
  exit 0
fi

conf_nocomment="$(echo "$conf_text" | sed 's/\/\/.*$//' | grep -Ev '^[[:space:]]*#')"

# -----------------------------
# 4. 설정 파싱 (AWK) - 원본 로직 유지
# -----------------------------
parsed_results="$(
echo "$conf_nocomment" | awk '
BEGIN {
  in_options=0; in_zone=0; in_update=0;
  zone_name=""; update_content="";
  g_seen=0; g_any=0; g_none=0;
  z_seen=0; z_any=0; z_none=0;
  is_master=0;
}

^[[:space:]]*options[[:space:]]*\{/ { in_options=1; }

^[[:space:]]*zone[[:space:]]+"/ {
  in_zone=1;
  match($0,/zone[[:space:]]+"[^"]+"/);
  zone_name=substr($0,RSTART,RLENGTH);
  z_seen=0; z_any=0; z_none=0; is_master=0;
}

in_zone && /type[[:space:]]+(master|primary)[[:space:]]*;/ { is_master=1; }

/allow-update[[:space:]]*\{/ {
  in_update=1; update_content="";
  line=$0; sub(/.*allow-update[[:space:]]*\{/,"",line);
  update_content=line;
}

in_update {
  if ($0 !~ /allow-update[[:space:]]*\{/) update_content=update_content" "$0;
  if (update_content ~ /\};/) {
    in_update=0;
    has_any=0; has_none=0;

    if (update_content ~ /"?any"?/) has_any=1;
    if (update_content ~ /0\.0\.0\.0\/0/) has_any=1;
    if (update_content ~ /::\/0/) has_any=1;
    if (update_content ~ /"?none"?/) has_none=1;

    if (in_options && !in_zone) {
      g_seen=1; g_any=has_any; g_none=has_none;
    } else if (in_zone) {
      z_seen=1; z_any=has_any; z_none=has_none;
    }
  }
}

in_options && /^[[:space:]]*\};/ { in_options=0; }

in_zone && /^[[:space:]]*\};/ {
  if (is_master) print "Z|"zone_name"|"z_seen"|"z_any"|"z_none;
  in_zone=0; zone_name="";
}

END { print "G|"g_seen"|"g_any"|"g_none; }
'
)"

# -----------------------------
# 5. 결과 분석
# -----------------------------
global_line="$(echo "$parsed_results" | grep '^G|')"
global_seen="$(echo "$global_line" | cut -d'|' -f2)"
global_any="$(echo "$global_line" | cut -d'|' -f3)"
global_none="$(echo "$global_line" | cut -d'|' -f4)"

while IFS= read -r line; do
  [[ "$line" != Z* ]] && continue

  zname="$(echo "$line" | cut -d'|' -f2)"
  z_seen="$(echo "$line" | cut -d'|' -f3)"
  z_any="$(echo "$line" | cut -d'|' -f4)"
  z_none="$(echo "$line" | cut -d'|' -f5)"

  master_zones=$((master_zones+1))

  if [[ "$z_seen" == "1" ]]; then
    if [[ "$z_any" == "1" ]]; then
      vuln_zones=$((vuln_zones+1))
      vuln_reasons+=("${zname}(전체 허용)")
    elif [[ "$z_none" == "1" ]]; then
      :
    else
      manual_zones=$((manual_zones+1))
      manual_reasons+=("${zname}(제한 허용 - ACL/KEY 확인 필요)")
    fi
  else
    if [[ "$global_seen" == "1" ]]; then
      if [[ "$global_any" == "1" ]]; then
        vuln_zones=$((vuln_zones+1))
        vuln_reasons+=("${zname}(전역 전체 허용 상속)")
      elif [[ "$global_none" == "1" ]]; then
        :
      else
        manual_zones=$((manual_zones+1))
        manual_reasons+=("${zname}(전역 제한 허용 상속)")
      fi
    fi
  fi
done < <(echo "$parsed_results")

# -----------------------------
# 6. 최종 판정
# -----------------------------
if (( master_zones == 0 )); then
  status="양호"
  current_state="Master/Primary Zone 없음"
elif (( vuln_zones > 0 )); then
  status="취약"
  msg=""
  for r in "${vuln_reasons[@]}"; do msg+="$r, "; done
  current_state="취약 존 ${vuln_zones}개: ${msg%, }"
elif (( manual_zones > 0 )); then
  status="수동 확인 필요"
  msg=""
  for r in "${manual_reasons[@]}"; do msg+="$r, "; done
  current_state="동적 업데이트 제한 허용 - 수동 확인 필요: ${msg%, }"
else
  status="양호"
  current_state="동적 업데이트 비활성 또는 적절한 접근통제 적용됨"
fi

printf "%s\n%s\n" "$status" "$current_state"
