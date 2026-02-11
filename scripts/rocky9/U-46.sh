#!/bin/bash

################################################################################
# KISA 취약점 분석: U-46 (Rocky 9)
# 항목명: 일반 사용자의 메일 서비스 실행 방지
# 점검 내용: SMTP 서비스 사용 시 일반 사용자의 q 옵션 제한 여부 점검
# 판단 기준:
#   양호: 일반 사용자의 메일 서비스 실행 방지가 설정된 경우
#   취약: 일반 사용자의 메일 서비스 실행 방지가 설정되어 있지 않은 경우
# 위험도: 상
################################################################################

status="양호"
current_state="메일 서비스 미사용(비활성)로 판단"

vuln_reasons=()
fail_reasons=()

used_any=false

# -----------------------------
# 공통: systemd active 여부(간단)
# -----------------------------
is_active() {
  local unit="$1"
  # systemctl이 없으면 active 확인 불가 -> false
  command -v systemctl >/dev/null 2>&1 || return 1
  # unit이 active면 true
  systemctl is-active --quiet "$unit" 2>/dev/null
}

# -----------------------------
# 1) Sendmail: restrictqrun 설정
# -----------------------------
sendmail_cf="/etc/mail/sendmail.cf"

# sendmail 서비스가 active면 사용 중으로 판단
if is_active "sendmail.service"; then
  used_any=true

  # sendmail.cf가 없으면 점검 불가
  if [[ ! -f "$sendmail_cf" ]]; then
    fail_reasons+=("Sendmail 사용 중이나 ${sendmail_cf} 미존재")
  else
    # PrivacyOptions 라인에 restrictqrun 포함이면 양호
    # (주석 라인 제외)
    if grep -Eiv '^[[:space:]]*#' "$sendmail_cf" 2>/dev/null \
      | grep -Eiq '^[[:space:]]*PrivacyOptions[[:space:]]*=.*restrictqrun'; then
      : # 양호 근거는 최종 current_state에서 요약
    else
      # if: restrictqrun 미포함이면 취약
      vuln_reasons+=("Sendmail: PrivacyOptions에 restrictqrun 미설정")
    fi
  fi
fi

# -----------------------------
# 2) Postfix: postsuper o-x 여부
# -----------------------------
postsuper="/usr/sbin/postsuper"

# postfix 서비스가 active면 사용 중으로 판단
if is_active "postfix.service"; then
  used_any=true

  # postsuper 파일이 없으면 점검 불가
  if [[ ! -e "$postsuper" ]]; then
    fail_reasons+=("Postfix 사용 중이나 ${postsuper} 미존재")
  else
    perm="$(stat -c '%a' "$postsuper" 2>/dev/null || echo "")"
    # if: 권한 확인 실패면 점검 불가
    if [[ -z "$perm" ]]; then
      fail_reasons+=("Postfix: ${postsuper} 권한 확인 실패")
    else
      o=$(( perm % 10 ))
      # if: other 실행 비트(1) 존재하면 일반 사용자 실행 가능 -> 취약
      if (( (o & 1) == 1 )); then
        vuln_reasons+=("Postfix: ${postsuper} other 실행권한 존재(perm=${perm})")
      fi
    fi
  fi
fi

# -----------------------------
# 3) Exim: exiqgrep o-x 여부
# -----------------------------
exiqgrep="/usr/sbin/exiqgrep"

# exim 서비스가 active면 사용 중으로 판단
if is_active "exim.service"; then
  used_any=true

  # exiqgrep 파일이 없으면 점검 불가
  if [[ ! -e "$exiqgrep" ]]; then
    fail_reasons+=("Exim 사용 중이나 ${exiqgrep} 미존재")
  else
    perm="$(stat -c '%a' "$exiqgrep" 2>/dev/null || echo "")"
    # if: 권한 확인 실패면 점검 불가
    if [[ -z "$perm" ]]; then
      fail_reasons+=("Exim: ${exiqgrep} 권한 확인 실패")
    else
      o=$(( perm % 10 ))
      # if: other 실행 비트(1) 존재하면 취약
      if (( (o & 1) == 1 )); then
        vuln_reasons+=("Exim: ${exiqgrep} other 실행권한 존재(perm=${perm})")
      fi
    fi
  fi
fi

# -----------------------------
# 4) 최종 판정
# -----------------------------
# 메일 서비스가 사용 중이 아니면 양호(N/A 취급)
if [[ "$used_any" == false ]]; then
  status="양호"
  current_state="메일 서비스 미사용(비활성): sendmail/postfix/exim active 아님"

# 점검 불가 사유가 있으면 점검 불가(사용 중인데 확인 불가)
elif (( ${#fail_reasons[@]} > 0 )); then
  status="점검 불가"
  current_state="$(printf "%s; " "${fail_reasons[@]}")"

# 취약 사유가 하나라도 있으면 취약
elif (( ${#vuln_reasons[@]} > 0 )); then
  status="취약"
  current_state="$(printf "%s; " "${vuln_reasons[@]}")"

# 사용 중이며 요구 설정이 모두 충족되면 양호
else
  status="양호"
  current_state="메일 서비스 사용 중이며 일반 사용자 q옵션 제한 설정(또는 실행권한 제거) 적용됨"
fi

printf "%s\n%s\n" "$status" "$current_state"
