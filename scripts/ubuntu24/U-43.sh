#!/bin/bash

################################################################################
# KISA 취약점 분석: U-43 (Ubuntu 24)
# 항목명: NIS, NIS+ 점검
# 점검 내용: 안전하지 않은 NIS 서비스 비활성화, 불가피 사용 시 NIS+ 사용 여부 점검
# 판단 기준:
#   양호: NIS 서비스가 비활성화되어 있거나, 불가피하게 사용 시 NIS+ 서비스를 사용하는 경우
#   취약: NIS 서비스가 활성화된 경우
# 출력 규칙:
#   1번째 줄: STATUS (양호|취약|수동 확인 필요|점검 불가)
#   2번째 줄: CURRENT_STATE (요약 문자열)
################################################################################

status="양호"
current_state="NIS/NIS+ 서비스 미사용"

has_cmd() { command -v "$1" >/dev/null 2>&1; }

# Ubuntu에서 주로 등장하는 NIS 관련 구성요소(서비스/프로세스)
nis_units=(
  ypserv.service
  ypbind.service
  ypxfrd.service
  rpc-ypxfrd.service
  yppasswdd.service
  rpc-yppasswdd.service
  ypupdated.service
  rpc-ypupdated.service
)

nis_procs=(
  ypserv
  ypbind
  ypxfrd
  rpc.yppasswdd
  rpc.ypupdated
)

# NIS+ (Ubuntu에서 거의 없지만, 기준 반영)
nisplus_units=(
  rpc-nisd.service
)

nisplus_procs=(
  rpc.nisd
)

nis_hits=()
nisplus_hits=()
manual_notes=()

# --------------------------------------------------
# 1) systemd 기반 점검 (active/enabled)
# --------------------------------------------------
if has_cmd systemctl; then
  for u in "${nis_units[@]}"; do
    if systemctl is-active --quiet "$u" 2>/dev/null; then
      nis_hits+=("systemd:active:${u}")
    fi
    if systemctl is-enabled --quiet "$u" 2>/dev/null; then
      nis_hits+=("systemd:enabled:${u}")
    fi
  done

  for u in "${nisplus_units[@]}"; do
    if systemctl is-active --quiet "$u" 2>/dev/null; then
      nisplus_hits+=("systemd:active:${u}")
    fi
    if systemctl is-enabled --quiet "$u" 2>/dev/null; then
      nisplus_hits+=("systemd:enabled:${u}")
    fi
  done
else
  manual_notes+=("systemctl 없음")
fi

# --------------------------------------------------
# 2) 프로세스 기반 점검
# --------------------------------------------------
if has_cmd ps; then
  ps_out="$(ps -eo comm,args 2>/dev/null)"

  for p in "${nis_procs[@]}"; do
    if echo "$ps_out" | grep -qE "(^|[[:space:]]|/)${p}([[:space:]]|$)"; then
      nis_hits+=("process:${p}")
    fi
  done

  for p in "${nisplus_procs[@]}"; do
    if echo "$ps_out" | grep -qE "(^|[[:space:]]|/)${p}([[:space:]]|$)"; then
      nisplus_hits+=("process:${p}")
    fi
  done
else
  manual_notes+=("ps 없음")
fi

# --------------------------------------------------
# 3) NIS 바인딩 여부(클라이언트) - ypwhich
# --------------------------------------------------
if has_cmd ypwhich; then
  if ypwhich >/dev/null 2>&1; then
    nis_hits+=("ypwhich:NIS서버바인딩됨")
  fi
fi

# --------------------------------------------------
# 4) 설정 기반 보조 점검(오탐 방지용: '정황'만 표시)
#   - /etc/nsswitch.conf 에 nis/yp 항목 존재
#   - /etc/yp.conf 존재
#   - NIS 도메인 설정(domainname)
# --------------------------------------------------
if [[ -r /etc/nsswitch.conf ]]; then
  if grep -Eiq '^[[:space:]]*(passwd|group|shadow)[[:space:]]*:[^#]*(\bnis\b|\byp\b)' /etc/nsswitch.conf; then
    # 서비스가 안 떠도 "사용 가능성"은 있으니 수동 확인 메모로만 남김
    manual_notes+=("nsswitch:nis/yp 사용 흔적")
  fi
fi

if [[ -f /etc/yp.conf ]]; then
  manual_notes+=("config:/etc/yp.conf 존재")
fi

if has_cmd domainname; then
  dn="$(domainname 2>/dev/null | tr -d '[:space:]')"
  if [[ -n "$dn" && "$dn" != "(none)" && "$dn" != "none" ]]; then
    manual_notes+=("domainname:${dn}")
  fi
fi

# --------------------------------------------------
# 5) 최종 판정
# --------------------------------------------------
# NIS가 조금이라도 활성/사용이면 '취약'
if (( ${#nis_hits[@]} > 0 )); then
  status="취약"
  detail="$(IFS=', '; echo "${nis_hits[*]}")"
  current_state="NIS 서비스 활성/사용 정황: ${detail}"

  if (( ${#nisplus_hits[@]} > 0 )); then
    detail2="$(IFS=', '; echo "${nisplus_hits[*]}")"
    current_state="${current_state}; NIS+도 감지: ${detail2}"
  fi

# NIS는 없고 NIS+만 있으면 '양호'
elif (( ${#nisplus_hits[@]} > 0 )); then
  status="양호"
  detail2="$(IFS=', '; echo "${nisplus_hits[*]}")"
  current_state="NIS 비활성 + NIS+ 사용: ${detail2}"

# 둘 다 없으면 '양호' (단, 도구가 너무 없으면 수동 확인 필요)
else
  if (( ${#manual_notes[@]} > 0 )) && ! has_cmd systemctl && ! has_cmd ps; then
    status="수동 확인 필요"
    current_state="NIS/NIS+ 실행 여부를 충분히 확인할 도구 부족: $(IFS=', '; echo "${manual_notes[*]}")"
  else
    status="양호"
    if (( ${#manual_notes[@]} > 0 )); then
      current_state="NIS/NIS+ 서비스 미사용(참고: $(IFS=', '; echo "${manual_notes[*]}"))"
    else
      current_state="NIS/NIS+ 서비스 미사용"
    fi
  fi
fi

printf "%s\n%s\n" "$status" "$current_state"
