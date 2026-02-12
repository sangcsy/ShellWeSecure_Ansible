#!/bin/bash

################################################################################
# KISA 취약점 분석: U-46 (Ubuntu 24 전용)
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
  command -v systemctl >/dev/null 2>&1 || return 1
  systemctl is-active --quiet "$unit" 2>/dev/null
}

# -----------------------------
# 유틸: 여러 유닛 후보 중 하나라도 active면 true
# -----------------------------
any_unit_active() {
  local u
  for u in "$@"; do
    [[ -n "$u" ]] || continue
    if is_active "$u"; then
      return 0
    fi
  done
  return 1
}

# -----------------------------
# 유틸: 바이너리 경로 찾기(우선 고정경로, 없으면 command -v)
# -----------------------------
find_bin() {
  local fixed="$1"
  local name="$2"

  if [[ -n "$fixed" && -e "$fixed" ]]; then
    echo "$fixed"
    return 0
  fi

  command -v "$name" 2>/dev/null
}

# -----------------------------
# 1) Sendmail: restrictqrun 설정
#  - Ubuntu에선 기본적으로 잘 안 쓰지만, 설치된 경우 유닛명은 보통 sendmail.service
# -----------------------------
sendmail_cf="/etc/mail/sendmail.cf"

# sendmail 유닛 후보(최소)
if any_unit_active "sendmail.service"; then
  used_any=true

  if [[ ! -f "$sendmail_cf" ]]; then
    fail_reasons+=("Sendmail 사용 중이나 ${sendmail_cf} 미존재")
  else
    if grep -Eiv '^[[:space:]]*#' "$sendmail_cf" 2>/dev/null \
      | grep -Eiq '^[[:space:]]*PrivacyOptions[[:space:]]*=.*restrictqrun'; then
      :
    else
      vuln_reasons+=("Sendmail: PrivacyOptions에 restrictqrun 미설정")
    fi
  fi
fi

# -----------------------------
# 2) Postfix: postsuper o-x 여부
# -----------------------------
# Ubuntu에서도 대개 /usr/sbin/postsuper 이지만, PATH/설치상태 차이를 고려해 탐색
postsuper_path="$(find_bin "/usr/sbin/postsuper" "postsuper")"

if any_unit_active "postfix.service"; then
  used_any=true

  if [[ -z "$postsuper_path" || ! -e "$postsuper_path" ]]; then
    fail_reasons+=("Postfix 사용 중이나 postsuper 미존재")
  else
    perm="$(stat -c '%a' "$postsuper_path" 2>/dev/null || echo "")"
    if [[ -z "$perm" ]]; then
      fail_reasons+=("Postfix: ${postsuper_path} 권한 확인 실패")
    else
      o=$(( perm % 10 ))
      if (( (o & 1) == 1 )); then
        vuln_reasons+=("Postfix: ${postsuper_path} other 실행권한 존재(perm=${perm})")
      fi
    fi
  fi
fi

# -----------------------------
# 3) Exim: exiqgrep o-x 여부
#  - Ubuntu는 exim4.service가 일반적이므로 유닛 후보를 보강
# -----------------------------
exiqgrep_path="$(find_bin "/usr/sbin/exiqgrep" "exiqgrep")"

if any_unit_active "exim4.service" "exim.service"; then
  used_any=true

  if [[ -z "$exiqgrep_path" || ! -e "$exiqgrep_path" ]]; then
    fail_reasons+=("Exim 사용 중이나 exiqgrep 미존재")
  else
    perm="$(stat -c '%a' "$exiqgrep_path" 2>/dev/null || echo "")"
    if [[ -z "$perm" ]]; then
      fail_reasons+=("Exim: ${exiqgrep_path} 권한 확인 실패")
    else
      o=$(( perm % 10 ))
      if (( (o & 1) == 1 )); then
        vuln_reasons+=("Exim: ${exiqgrep_path} other 실행권한 존재(perm=${perm})")
      fi
    fi
  fi
fi

# -----------------------------
# 4) 최종 판정
# -----------------------------
if [[ "$used_any" == false ]]; then
  status="양호"
  current_state="메일 서비스 미사용(비활성): sendmail/postfix/exim4 active 아님"

elif (( ${#fail_reasons[@]} > 0 )); then
  status="점검 불가"
  current_state="$(printf "%s; " "${fail_reasons[@]}")"
  current_state="${current_state%; }"

elif (( ${#vuln_reasons[@]} > 0 )); then
  status="취약"
  current_state="$(printf "%s; " "${vuln_reasons[@]}")"
  current_state="${current_state%; }"

else
  status="양호"
  current_state="메일 서비스 사용 중이며 일반 사용자 q옵션 제한 설정(또는 실행권한 제거) 적용됨"
fi

printf "%s\n%s\n" "$status" "$current_state"
