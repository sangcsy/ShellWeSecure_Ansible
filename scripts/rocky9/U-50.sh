#!/bin/bash

################################################################################
# KISA 취약점 분석: U-50 (Rocky 9) 
# 항목명: DNS Zone Transfer 설정
# 점검 내용: DNS 서버(BIND)의 Zone Transfer(AXFR) 접근 제한 설정 여부 점검
# 판단 기준:
#   양호: Zone Transfer가 허가된 대상만 가능하도록 제한된 경우
#   취약: Zone Transfer가 제한되지 않은 경우(임의 호스트 허용 등)
# 위험도: 상
################################################################################

status="양호"
current_state="DNS(named) 서비스 미사용(N/A)"

# 내부 상태
used_any=false
config_ok=true

master_zones=0
vuln_zones=0
manual_zones=0

vuln_reasons=()
manual_reasons=()

# -----------------------------
# Rocky9: active 또는 enabled면 사용(운영 대상)으로 판단
# -----------------------------
is_active() {
  command -v systemctl >/dev/null 2>&1 || return 1
  systemctl is-active --quiet "$1" 2>/dev/null
}
is_enabled() {
  command -v systemctl >/dev/null 2>&1 || return 1
  systemctl is-enabled --quiet "$1" 2>/dev/null
}

if is_active "named.service" || is_enabled "named.service"; then
  used_any=true
fi

if [[ "$used_any" == false ]]; then
  status="양호"
  current_state="DNS(named) 서비스 미사용(active/enabled 아님)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# -----------------------------
# 1) 설정 전문 추출
# -----------------------------
conf_text=""

if command -v named-checkconf >/dev/null 2>&1; then
  conf_text="$(named-checkconf -p 2>/dev/null)"
  [[ -z "$conf_text" ]] && conf_text=""
fi

if [[ -z "$conf_text" ]]; then
  if [[ -r /etc/named.conf ]]; then
    conf_text="$(cat /etc/named.conf 2>/dev/null)"
  else
    config_ok=false
  fi
fi

if [[ "$config_ok" != true ]]; then
  status="점검 불가"
  current_state="named 사용(active/enabled)이나 설정 파일 읽기 불가(/etc/named.conf)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# 주석 제거(단, named-checkconf -p는 주석이 거의 없지만 fallback 대비)
conf_nocomment="$(printf "%s\n" "$conf_text" | sed 's/\/\/.*$//' | grep -Ev '^[[:space:]]*#')"

# -----------------------------
# 2) 전역(options) allow-transfer 파악(단일 라인만 확정 판정)
# -----------------------------
global_allow_line="$(
  printf "%s\n" "$conf_nocomment" | awk '
    BEGIN{inopt=0}
    /^[[:space:]]*options[[:space:]]*\{/ {inopt=1}
    inopt==1 && /allow-transfer[[:space:]]*\{/ {print; exit}
    inopt==1 && /^[[:space:]]*\};[[:space:]]*$/ {inopt=0}
  '
)"

global_any=false
global_restrictive=false
global_uncertain=false

if [[ -n "$global_allow_line" ]]; then
  # 단일 라인에 닫는 "};"가 없으면(멀티라인) 불확실 -> 수동 확인
  if ! echo "$global_allow_line" | grep -Eq '\};[[:space:]]*$'; then
    global_uncertain=true
  else
    if echo "$global_allow_line" | grep -Eiq 'allow-transfer[[:space:]]*\{[^}]*\bany\b[[:space:]]*;'; then
      global_any=true
    else
      global_restrictive=true
    fi
  fi
fi

if [[ "$global_uncertain" == true ]]; then
  manual_reasons+=("전역(options) allow-transfer 멀티라인/파싱불가: 수동 확인 필요")
fi

# -----------------------------
# 3) zone(type master)별 allow-transfer 점검
#    - 파싱 안정성을 위해 awk에서 zone 단위로 라인을 수집하고 결과를 출력
# -----------------------------
zone_results="$(
  printf "%s\n" "$conf_nocomment" | awk '
    function trim(s){ gsub(/^[ \t]+|[ \t]+$/,"",s); return s }
    BEGIN{
      inzone=0; brace=0; ismaster=0; allow_seen=0; allow_any=0; allow_uncertain=0; zname="";
    }
    /^[[:space:]]*zone[[:space:]]+"/ {
      inzone=1; brace=0; ismaster=0; allow_seen=0; allow_any=0; allow_uncertain=0;
      # zone "name" IN { ...
      match($0,/zone[[:space:]]+"[^"]+"/);
      zname=substr($0,RSTART,RLENGTH);
    }
    inzone==1 {
      # brace counting (rough but works well on -p output)
      # count { and } on the line
      c1=gsub(/\{/,"{"); c2=gsub(/\}/,"}");
      brace += c1 - c2;

      if ($0 ~ /type[[:space:]]+master[[:space:]]*;/) ismaster=1;

      # allow-transfer block detection
      if ($0 ~ /allow-transfer[[:space:]]*\{/) {
        allow_seen=1;
        # if same line has "};" then we can inspect content; else uncertain
        if ($0 ~ /\};[[:space:]]*$/) {
          if ($0 ~ /\bany\b[[:space:]]*;/) allow_any=1;
        } else {
          allow_uncertain=1;
        }
      }

      # end of zone: brace back to 0 and saw at least one closing }
      if (brace<=0 && $0 ~ /\};[[:space:]]*$/) {
        if (ismaster==1) {
          # emit: Z|allow_seen|allow_any|allow_uncertain|zname
          printf("Z|%d|%d|%d|%s\n", allow_seen, allow_any, allow_uncertain, zname);
        }
        inzone=0; brace=0; ismaster=0; allow_seen=0; allow_any=0; allow_uncertain=0; zname="";
      }
    }
  '
)"

# 프로세스 치환으로 서브쉘 문제 방지
while IFS= read -r line; do
  [[ -z "$line" ]] && continue
  # line: Z|seen|any|uncertain|zone "name"
  seen="$(echo "$line" | awk -F'|' '{print $2}')"
  any="$(echo "$line" | awk -F'|' '{print $3}')"
  uncertain="$(echo "$line" | awk -F'|' '{print $4}')"
  zname="$(echo "$line" | awk -F'|' '{print $5}')"

  master_zones=$((master_zones + 1))

  if [[ "$uncertain" == "1" ]]; then
    manual_zones=$((manual_zones + 1))
    manual_reasons+=("${zname}: allow-transfer 멀티라인/파싱불가(수동 확인)")
    continue
  fi

  if [[ "$seen" == "1" ]]; then
    if [[ "$any" == "1" ]]; then
      vuln_zones=$((vuln_zones + 1))
      vuln_reasons+=("${zname}: allow-transfer에 any 허용(취약)")
    fi
  else
    # zone에 allow-transfer가 없으면 전역 정책으로 판단
    if [[ "$global_any" == true ]]; then
      vuln_zones=$((vuln_zones + 1))
      vuln_reasons+=("${zname}: zone별 allow-transfer 미설정 + 전역 allow-transfer any(취약)")
    elif [[ "$global_restrictive" == true ]]; then
      # 전역 제한이 있으면 zone 미설정도 양호로 간주
      :
    else
      # 전역에 allow-transfer가 아예 없거나(또는 파싱 불가) 제한 근거가 부족
      if [[ "$global_uncertain" == true ]]; then
        manual_zones=$((manual_zones + 1))
        manual_reasons+=("${zname}: zone별 allow-transfer 미설정 + 전역 allow-transfer 불확실(수동 확인)")
      else
        vuln_zones=$((vuln_zones + 1))
        vuln_reasons+=("${zname}: zone별 allow-transfer 미설정 + 전역 제한 미설정(취약)")
      fi
    fi
  fi
done < <(printf "%s\n" "$zone_results")

# -----------------------------
# 4) 최종 판정
# -----------------------------
if (( master_zones == 0 )); then
  status="양호"
  current_state="권한있는 존(type master) 미구성(N/A)"

elif (( vuln_zones > 0 )); then
  status="취약"
  # 사유는 400자 내로 요약
  msg="$(printf "%s; " "${vuln_reasons[@]}")"
  msg="${msg%"; "}"
  current_state="취약 존 발견(${vuln_zones}/${master_zones}): ${msg:0:400}"

elif (( manual_zones > 0 )) || (( ${#manual_reasons[@]} > 0 )); then
  status="수동 확인 필요"
  msg="$(printf "%s; " "${manual_reasons[@]}")"
  msg="${msg%"; "}"
  current_state="존 전송 제한 설정 일부 확인 불가(${manual_zones}/${master_zones}): ${msg:0:400}"

else
  status="양호"
  current_state="master 존(${master_zones})에 대해 zone transfer 제한 설정 확인(전역/존 단위)"
fi

printf "%s\n%s\n" "$status" "$current_state"
