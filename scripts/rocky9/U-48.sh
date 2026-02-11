#!/bin/bash

################################################################################
# KISA 취약점 분석: U-48 (Rocky 9)
# 항목명: expn, vrfy 명령어 제한 
# 점검 내용: SMTP 서비스 사용 시 expn, vrfy 명령어 사용 금지 설정 여부 점검
# 판단 기준:
#   양호: noexpn, novrfy 옵션이 설정된 경우
#   취약: noexpn, novrfy 옵션이 설정되어 있지 않은 경우
# 위험도: 중
################################################################################

status="양호"
current_state="expn/vrfy 제한 설정 양호"

details=()
has_vuln="no"
has_check_fail="no"
has_manual="no"
used_any="no"

# --------------------------------------------------
# 공통: systemd active + ps 보조로 "사용 중" 판단
# --------------------------------------------------
is_active() {
  command -v systemctl >/dev/null 2>&1 || return 1
  systemctl is-active --quiet "$1" 2>/dev/null
}

proc_running() {
  local pat="$1"
  ps -ef 2>/dev/null | grep -E "$pat" >/dev/null 2>&1
}

# --------------------------------------------------
# 0) SMTP(메일) 서비스 사용 여부 확인
# --------------------------------------------------
sendmail_used=false
postfix_used=false
exim_used=false

if is_active "sendmail.service" || proc_running '[s]endmail'; then
  sendmail_used=true
  used_any="yes"
fi

if is_active "postfix.service" || proc_running '[p]ostfix/(master|pickup|qmgr)'; then
  postfix_used=true
  used_any="yes"
fi

if is_active "exim.service" || is_active "exim4.service" || proc_running '[e]xim'; then
  exim_used=true
  used_any="yes"
fi

# SMTP 미사용이면 N/A로 양호
if [[ "$used_any" != "yes" ]]; then
  status="양호"
  current_state="SMTP(메일) 서비스 미사용(N/A)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# --------------------------------------------------
# 1) Sendmail 점검: PrivacyOptions에 noexpn+novrfy 또는 goaway
# --------------------------------------------------
if [[ "$sendmail_used" == true ]]; then
  sendmail_cf="/etc/mail/sendmail.cf"

  if [[ ! -r "$sendmail_cf" ]]; then
    has_check_fail="yes"
    details+=("Sendmail(used): sendmail.cf 읽기 불가(${sendmail_cf})")
  else
    # 주석 제외 + PrivacyOptions 라인 중 "마지막 설정" 우선
    # (sendmail.cf는 'O PrivacyOptions=...' 형태가 흔함)
    po_line="$(grep -Eiv '^[[:space:]]*#' "$sendmail_cf" 2>/dev/null | \
              grep -Ei 'PrivacyOptions' | tail -n 1)"

    if [[ -z "$po_line" ]]; then
      has_vuln="yes"
      details+=("Sendmail(used): PrivacyOptions 미발견(취약)")
    else
      if echo "$po_line" | grep -qi 'goaway'; then
        details+=("Sendmail(used): goaway 설정 확인(양호)")
      else
        if echo "$po_line" | grep -qi 'noexpn' && echo "$po_line" | grep -qi 'novrfy'; then
          details+=("Sendmail(used): noexpn+novrfy 설정 확인(양호)")
        else
          has_vuln="yes"
          details+=("Sendmail(used): noexpn/novrfy 미설정(취약)")
        fi
      fi
    fi
  fi
fi

# --------------------------------------------------
# 2) Postfix 점검: disable_vrfy_command = yes
# --------------------------------------------------
if [[ "$postfix_used" == true ]]; then
  postfix_cf="/etc/postfix/main.cf"

  if [[ ! -r "$postfix_cf" ]]; then
    has_check_fail="yes"
    details+=("Postfix(used): main.cf 읽기 불가(${postfix_cf})")
  else
    dv_line="$(grep -Eiv '^[[:space:]]*#' "$postfix_cf" 2>/dev/null | \
              grep -Ei '^[[:space:]]*disable_vrfy_command[[:space:]]*=' | tail -n 1)"

    if [[ -z "$dv_line" ]]; then
      has_vuln="yes"
      details+=("Postfix(used): disable_vrfy_command 미설정(취약)")
    else
      val="$(echo "$dv_line" | awk -F= '{print $2}' | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')"
      if [[ "$val" == "yes" ]]; then
        details+=("Postfix(used): disable_vrfy_command=yes(양호)")
      else
        has_vuln="yes"
        details+=("Postfix(used): disable_vrfy_command!=yes(취약)")
      fi
    fi
  fi
fi

# --------------------------------------------------
# 3) Exim 점검: 구성 편차가 커서 '양호 확정' 대신 보수적으로 수동 확인
# --------------------------------------------------
if [[ "$exim_used" == true ]]; then
  exim_cf=""
  if [[ -r "/etc/exim/exim.conf" ]]; then
    exim_cf="/etc/exim/exim.conf"
  elif [[ -r "/etc/exim4/exim4.conf" ]]; then
    exim_cf="/etc/exim4/exim4.conf"
  fi

  if [[ -z "$exim_cf" ]]; then
    has_check_fail="yes"
    details+=("Exim(used): 설정 파일 읽기 불가(/etc/exim/exim.conf 또는 /etc/exim4/exim4.conf)")
  else
    # 기준서 취지(허용 금지)를 자동으로 단정하기 어려워 수동 확인 필요로 처리
    # 단, 명시적으로 허용(accept) 설정이 보이면 취약으로 올림
    allow_vrfy="$(grep -Eiv '^[[:space:]]*#' "$exim_cf" 2>/dev/null | \
                  grep -Ei 'acl_smtp_vrfy[[:space:]]*=' | grep -Ei 'accept' | head -n 1)"
    allow_expn="$(grep -Eiv '^[[:space:]]*#' "$exim_cf" 2>/dev/null | \
                  grep -Ei 'acl_smtp_expn[[:space:]]*=' | grep -Ei 'accept' | head -n 1)"

    if [[ -n "$allow_vrfy" || -n "$allow_expn" ]]; then
      has_vuln="yes"
      details+=("Exim(used): vrfy/expn 허용(accept) 설정 존재(취약)")
    else
      has_manual="yes"
      details+=("Exim(used): 구성 편차로 vrfy/expn 제한 여부 수동 확인 필요(${exim_cf})")
    fi
  fi
fi

# --------------------------------------------------
# 4) 최종 판정
# --------------------------------------------------
if [[ "$has_vuln" == "yes" ]]; then
  status="취약"
elif [[ "$has_check_fail" == "yes" ]]; then
  status="점검 불가"
elif [[ "$has_manual" == "yes" ]]; then
  status="수동 확인 필요"
else
  status="양호"
fi

if ((${#details[@]} > 0)); then
  joined="$(printf "%s; " "${details[@]}")"
  joined="${joined%"; "}"
  current_state="${joined:0:400}"
fi

printf "%s\n%s\n" "$status" "$current_state"
