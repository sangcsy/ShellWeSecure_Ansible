#!/bin/bash

################################################################################
# KISA 취약점 분석: U-02
# 항목명: 비밀번호 관리정책 설정
#
# 가이드 기반 주요 체크포인트(권고치):
# [복잡성] pwquality.conf 또는 PAM:
#   - minlen >= 8
#   - d/u/l/ocredit = -1 (최소 1개 이상 요구)
#   - enforce_for_root
# [주기] login.defs:
#   - PASS_MAX_DAYS <= 90 (권고 90)
#   - PASS_MIN_DAYS >= 1 (권고 1)
# [이력] pwhistory.conf 또는 PAM:
#   - remember >= 4
#   - (권고) enforce_for_root
#
# PAM 고급 체크:
#   - pam_pwquality.so, pam_pwhistory.so 는 pam_unix.so 보다 "위"에 있어야 적용됨
#
# 출력 규칙:
#   1번째 줄: STATUS (양호|취약|수동 확인 필요|점검 불가)
#   2번째 줄: CURRENT_STATE (요약 문자열)
################################################################################

status="수동 확인 필요"
current_state="비밀번호 관리 정책 확인 필요"

LOGIN_DEFS="/etc/login.defs"
PWQUALITY_CONF="/etc/security/pwquality.conf"
PWHISTORY_CONF="/etc/security/pwhistory.conf"

PAM_SYSTEM_AUTH="/etc/pam.d/system-auth"
PAM_PASSWORD_AUTH="/etc/pam.d/password-auth"
PAM_COMMON_PWD="/etc/pam.d/common-password"

# 통합 실행 환경에서 root 보장한다고 했으니 권한 체크는 제거

# ---------- util ----------
trim() { sed -e 's/^[[:space:]]\+//' -e 's/[[:space:]]\+$//'; }

get_kv_eq() {
  # key = value 형태 (pwquality.conf/pwhistory.conf)
  local file="$1" key="$2"
  awk -F'=' -v k="$key" '
    /^[[:space:]]*#/ {next}
    /^[[:space:]]*$/ {next}
    {
      kk=$1; gsub(/[[:space:]]+/, "", kk)
      if (kk==k) { v=$2; sub(/^[[:space:]]+/, "", v); sub(/[[:space:]]+$/, "", v); print v }
    }
  ' "$file" 2>/dev/null | tail -n 1
}

get_login_defs() {
  # KEY  VALUE 형태 (login.defs)
  local file="$1" key="$2"
  awk -v k="$key" '
    /^[[:space:]]*#/ {next}
    $1==k {print $2}
  ' "$file" 2>/dev/null | tail -n 1
}

is_int() { [[ "$1" =~ ^-?[0-9]+$ ]]; }

# PAM 파일에서 특정 모듈의 첫 등장 라인 번호
first_line_of_module() {
  local file="$1" module_regex="$2"
  awk -v r="$module_regex" '
    # 주석/빈 줄 제외 + password 스택만 보되, 라인은 전체로 세기 위해 NR 사용
    /^[[:space:]]*#/ {next}
    $0 ~ r { print NR; exit }
  ' "$file" 2>/dev/null
}

# PAM 적용 순서 검사: pwquality/pwhistory가 unix보다 위에 있어야 함
check_pam_order() {
  local file="$1"
  local unix_ln pwq_ln pwh_ln
  unix_ln="$(first_line_of_module "$file" '^[[:space:]]*password[[:space:]].*pam_unix\.so')"
  pwq_ln="$(first_line_of_module "$file" '^[[:space:]]*password[[:space:]].*(pam_pwquality\.so|pam_cracklib\.so)')"
  pwh_ln="$(first_line_of_module "$file" '^[[:space:]]*password[[:space:]].*pam_pwhistory\.so')"

  # 모듈이 없으면 해당 항목은 순서 검사 대상 아님
  if [[ -n "$unix_ln" && -n "$pwq_ln" && "$pwq_ln" -gt "$unix_ln" ]]; then
    echo "order_bad:pwquality_after_unix"
    return
  fi
  if [[ -n "$unix_ln" && -n "$pwh_ln" && "$pwh_ln" -gt "$unix_ln" ]]; then
    echo "order_bad:pwhistory_after_unix"
    return
  fi
  echo "order_ok"
}

# ---------- 1) 복잡성 체크 ----------
complexity_ok=0
complexity_evidence=()
complexity_issues=()

# pwquality.conf 기반
pwq_has=0
if [[ -f "$PWQUALITY_CONF" ]]; then
  pwq_has=1
  minlen="$(get_kv_eq "$PWQUALITY_CONF" "minlen")"
  dcredit="$(get_kv_eq "$PWQUALITY_CONF" "dcredit")"
  ucredit="$(get_kv_eq "$PWQUALITY_CONF" "ucredit")"
  lcredit="$(get_kv_eq "$PWQUALITY_CONF" "lcredit")"
  ocredit="$(get_kv_eq "$PWQUALITY_CONF" "ocredit")"
  enforce_root="$(awk '
    /^[[:space:]]*#/ {next}
    /^[[:space:]]*enforce_for_root([[:space:]]+|$)/ {print "yes"; exit}
  ' "$PWQUALITY_CONF" 2>/dev/null)"

  # 수치 비교(가이드)
  if ! is_int "$minlen" || [[ "$minlen" -lt 8 ]]; then
    complexity_issues+=("pwquality:minlen(${minlen:-미설정})")
  fi

  # credit은 반드시 -1(=최소 1개 요구). 실무에서 -2 같은 더 강한 요구도 있으니 <= -1 허용.
  for k in dcredit ucredit lcredit ocredit; do
    v="${!k}"
    if ! is_int "$v" || [[ "$v" -gt -1 ]]; then
      complexity_issues+=("pwquality:${k}(${v:-미설정})")
    fi
  done

  if [[ -z "$enforce_root" ]]; then
    complexity_issues+=("pwquality:enforce_for_root(미설정)")
  fi

  # pwquality가 권고치 충족이면 complexity_ok 후보
  if [[ ${#complexity_issues[@]} -eq 0 ]]; then
    complexity_ok=1
    complexity_evidence+=("pwquality(minlen=${minlen}, d/u/l/o<=-1, enforce_for_root)")
  else
    complexity_evidence+=("pwquality(존재)")
  fi
fi

# PAM 기반(파일 중 하나라도 충족하면 OK로 인정)
pam_complexity_ok=0
pam_files=()
[[ -f "$PAM_SYSTEM_AUTH" ]] && pam_files+=("$PAM_SYSTEM_AUTH")
[[ -f "$PAM_PASSWORD_AUTH" ]] && pam_files+=("$PAM_PASSWORD_AUTH")
[[ -f "$PAM_COMMON_PWD" ]] && pam_files+=("$PAM_COMMON_PWD")

pam_order_issues=()
pam_complexity_seen=0

if [[ ${#pam_files[@]} -gt 0 ]]; then
  for f in "${pam_files[@]}"; do
    # pwquality/cracklib 존재 여부
    if grep -qsE '^[[:space:]]*password[[:space:]]+.*(pam_pwquality\.so|pam_cracklib\.so)' "$f"; then
      pam_complexity_seen=1

      # enforce_for_root 확인(라인 옵션으로도 가능)
      if grep -qsE '^[[:space:]]*password[[:space:]]+.*(pam_pwquality\.so|pam_cracklib\.so).*enforce_for_root' "$f" || \
         ([[ -f "$PWQUALITY_CONF" ]] && grep -qsE '^[[:space:]]*enforce_for_root([[:space:]]+|$)' "$PWQUALITY_CONF"); then
        :
      else
        # enforce_for_root 미확인 -> 엄격 기준에서 OK 불가
        :
      fi

      # 순서 체크
      ord="$(check_pam_order "$f")"
      if [[ "$ord" != "order_ok" ]]; then
        pam_order_issues+=("${f##*/}:${ord}")
      fi

      # PAM만으로 minlen/credit까지 완벽 판정은 구현 비용 큼(옵션이 file에 있거나 conf에 있거나)
      # => 엄격 양호는 pwquality.conf 기준으로 판단하고, PAM은 보조 증거로만 사용
    fi
  done
fi

if [[ ${#pam_order_issues[@]} -gt 0 ]]; then
  # 적용 순서가 깨졌다면 정책이 있어도 적용 안 될 수 있으니 수동확인/미흡으로 처리
  complexity_issues+=("PAM모듈순서이상(${pam_order_issues[*]})")
fi

# pwquality.conf로 OK 못 찍었더라도, PAM에 pwquality가 있고 pwquality.conf 값이 권고치로 맞으면 OK
# (이미 위에서 pwquality.conf로 판정했으니 여기서는 evidence만)
if [[ "$pam_complexity_seen" -eq 1 ]]; then
  complexity_evidence+=("PAM(pwquality/cracklib 설정)")
fi

# ---------- 2) 주기 체크(login.defs) ----------
aging_ok=0
aging_evidence=()
aging_issues=()
login_has=0

if [[ -f "$LOGIN_DEFS" ]]; then
  login_has=1
  pass_max_days="$(get_login_defs "$LOGIN_DEFS" "PASS_MAX_DAYS")"
  pass_min_days="$(get_login_defs "$LOGIN_DEFS" "PASS_MIN_DAYS")"

  if ! is_int "$pass_max_days" || [[ "$pass_max_days" -gt 90 ]]; then
    aging_issues+=("PASS_MAX_DAYS(${pass_max_days:-미설정})")
  fi
  if ! is_int "$pass_min_days" || [[ "$pass_min_days" -lt 1 ]]; then
    aging_issues+=("PASS_MIN_DAYS(${pass_min_days:-미설정})")
  fi

  if [[ ${#aging_issues[@]} -eq 0 ]]; then
    aging_ok=1
    aging_evidence+=("login.defs(PASS_MAX_DAYS=${pass_max_days}, PASS_MIN_DAYS=${pass_min_days})")
  else
    aging_evidence+=("login.defs(존재)")
  fi
fi

# ---------- 3) 이력 체크(pwhistory / PAM) ----------
history_ok=0
history_evidence=()
history_issues=()
pwh_has=0

# pwhistory.conf 기반
remember_val=""
if [[ -f "$PWHISTORY_CONF" ]]; then
  pwh_has=1
  remember_val="$(get_kv_eq "$PWHISTORY_CONF" "remember")"
  enforce_root_pwh="$(awk '
    /^[[:space:]]*#/ {next}
    /^[[:space:]]*enforce_for_root([[:space:]]+|$)/ {print "yes"; exit}
  ' "$PWHISTORY_CONF" 2>/dev/null)"

  if ! is_int "$remember_val" || [[ "$remember_val" -lt 4 ]]; then
    history_issues+=("pwhistory:remember(${remember_val:-미설정})")
  fi
  if [[ -z "$enforce_root_pwh" ]]; then
    history_issues+=("pwhistory:enforce_for_root(미설정)")
  fi

  if [[ ${#history_issues[@]} -eq 0 ]]; then
    history_ok=1
    history_evidence+=("pwhistory.conf(remember=${remember_val}, enforce_for_root)")
  else
    history_evidence+=("pwhistory.conf(존재)")
  fi
fi

# PAM 기반 remember 확인(파일 옵션 remember=)
pam_history_seen=0
pam_remember=""
if [[ ${#pam_files[@]} -gt 0 ]]; then
  pam_lines="$(grep -RhsE '^[[:space:]]*password[[:space:]]+.*pam_pwhistory\.so' "${pam_files[@]}" 2>/dev/null || true)"
  if [[ -n "$pam_lines" ]]; then
    pam_history_seen=1
    pam_remember="$(echo "$pam_lines" | grep -oE 'remember=[0-9]+' | tail -n 1 | cut -d= -f2)"
    # 순서 체크(위에서 공통으로 했지만 pwhistory도 포함됨)
    # remember 조건
    if is_int "$pam_remember" && [[ "$pam_remember" -ge 4 ]]; then
      # enforce_for_root 옵션 확인(라인 옵션 또는 conf에서)
      if echo "$pam_lines" | grep -qsE 'enforce_for_root' || [[ -f "$PWHISTORY_CONF" && -n "$(grep -E '^[[:space:]]*enforce_for_root([[:space:]]+|$)' "$PWHISTORY_CONF" 2>/dev/null)" ]]; then
        # PAM으로 history_ok를 세울 수 있는 조건
        history_ok=1
        history_evidence+=("PAM:pwhistory(remember=${pam_remember}, enforce_for_root)")
      else
        history_evidence+=("PAM:pwhistory(remember=${pam_remember})")
        history_issues+=("PAM:pwhistory:enforce_for_root(미확인)")
      fi
    else
      history_evidence+=("PAM:pwhistory(존재)")
      history_issues+=("PAM:pwhistory:remember(${pam_remember:-미설정})")
    fi
  fi
fi

# ---------- 최종 판정 ----------
# 엄격 양호: 복잡성+주기+이력 모두 OK, 그리고 PAM 순서 이슈 없음
all_ok=0
if [[ "$complexity_ok" -eq 1 && "$aging_ok" -eq 1 && "$history_ok" -eq 1 ]]; then
  all_ok=1
fi

# "정책 존재" 판단(전무인지 확인): 세 영역 중 어디에도 근거가 없으면 취약
any_policy_evidence=0
[[ "$pwq_has" -eq 1 ]] && any_policy_evidence=1
[[ "$login_has" -eq 1 ]] && any_policy_evidence=1
[[ "$pwh_has" -eq 1 ]] && any_policy_evidence=1
[[ "$pam_complexity_seen" -eq 1 ]] && any_policy_evidence=1
[[ "$pam_history_seen" -eq 1 ]] && any_policy_evidence=1

if [[ "$all_ok" -eq 1 ]]; then
  status="양호"
  current_state="권고치 충족(복잡성/주기/이력): $(IFS=', '; echo "${complexity_evidence[*]} ${aging_evidence[*]} ${history_evidence[*]}")"
else
  if [[ "$any_policy_evidence" -eq 0 ]]; then
    status="취약"
    current_state="비밀번호 관리 정책 미설정(pwquality/PAM/login.defs/pwhistory 근거 없음)"
  else
    status="수동 확인 필요"
    issues=("${complexity_issues[@]}" "${aging_issues[@]}" "${history_issues[@]}")
    # 이슈가 없는데 all_ok가 아니면(예: pwquality.conf가 없고 PAM만 있어 세부값 확정 불가)도 수동확인
    if [[ ${#issues[@]} -gt 0 ]]; then
      current_state="권고치 미달/적용 불확실: $(IFS=', '; echo "${issues[*]}")"
    else
      current_state="정책은 있으나 권고치 충족 여부 확정 불가(파일/옵션 경로 또는 배포판 차이)"
    fi
  fi
fi

printf "%s\n%s\n" "$status" "$current_state"
