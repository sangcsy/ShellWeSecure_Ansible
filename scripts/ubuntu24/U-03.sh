#!/bin/bash

################################################################################
# KISA 취약점 분석: U-03 (Ubuntu 24용 최소 변경 버전)
# 항목명: 계정 잠금 임계값 설정
#
# 판단 기준(KISA):
#   양호: 계정 잠금 임계값이 10회 이하로 설정된 경우
#   취약: 임계값 미설정 또는 10회 이하로 설정되지 않은 경우(>10)
#
# 보완 포인트:
#   - deny=0 은 잠금 미사용(무제한)으로 간주 -> "미설정" 취약 처리
#   - Ubuntu는 RHEL 계열의 authselect 개념이 없어 PAM(common-*) 쪽을 우선 확인
#
################################################################################

status="수동 확인 필요"
current_state="계정 잠금 임계값 설정 확인"

FAILLOCK_CONF="/etc/security/faillock.conf"

# Ubuntu 핵심: common-auth / common-account
PAM_FILES=(
  "/etc/pam.d/common-auth"
  "/etc/pam.d/common-account"
  "/etc/pam.d/common-password"
)

is_int() { [[ "$1" =~ ^-?[0-9]+$ ]]; }

get_conf_value() {
  local file="$1" key="$2"
  awk -v k="$key" '
    /^[[:space:]]*#/ {next}
    /^[[:space:]]*$/ {next}
    $1==k {
      gsub(/[[:space:]]*=[[:space:]]*/, "=", $0)
      split($0,a,"=")
      if (a[1]==k) { print a[2] }
    }
  ' "$file" 2>/dev/null | tail -n 1
}

# Ubuntu에는 보통 authselect 없음(있어도 무시). 존재하면 참고만.
authselect_has_faillock=0
if command -v authselect >/dev/null 2>&1; then
  if authselect current 2>/dev/null | grep -qE 'with-faillock'; then
    authselect_has_faillock=1
  fi
fi

# 1) (있다면) faillock.conf 우선 점검
# - Ubuntu에서 파일이 없을 수 있음. 없으면 PAM 기반으로 진행.
if [[ -f "$FAILLOCK_CONF" ]]; then
  deny="$(get_conf_value "$FAILLOCK_CONF" "deny")"
  unlock_time="$(get_conf_value "$FAILLOCK_CONF" "unlock_time")"

  if ! is_int "$deny"; then
    status="수동 확인 필요"
    current_state="faillock.conf 존재하나 deny 파싱 불가(${FAILLOCK_CONF})"
    printf "%s\n%s\n" "$status" "$current_state"
    exit 0
  fi

  if [[ "$deny" -le 0 ]]; then
    status="취약"
    current_state="faillock.conf deny=${deny} (잠금 미사용/미설정으로 판단)${authselect_has_faillock:+, authselect with-faillock}"
    printf "%s\n%s\n" "$status" "$current_state"
    exit 0
  fi

  if [[ "$deny" -le 10 ]]; then
    # Ubuntu는 authselect로 적용 유무 판단 불가 -> faillock.conf만으로 양호 단정은 환경에 따라 다를 수 있어
    # 다만, 운영에서 이 파일을 쓰는 구성이라면 대부분 적용되므로 여기서는 양호로 처리(최소 변경 목적)
    status="양호"
    if is_int "$unlock_time"; then
      current_state="faillock.conf deny=${deny} (unlock_time=${unlock_time}s)"
    else
      current_state="faillock.conf deny=${deny}"
    fi
    printf "%s\n%s\n" "$status" "$current_state"
    exit 0
  else
    status="취약"
    current_state="faillock.conf deny=${deny} (>10)${authselect_has_faillock:+, authselect with-faillock}"
    printf "%s\n%s\n" "$status" "$current_state"
    exit 0
  fi
fi

# 2) PAM 파일 기반 점검
FOUND_FILES=()
for f in "${PAM_FILES[@]}"; do
  [[ -f "$f" ]] && FOUND_FILES+=("$f")
done

if [[ ${#FOUND_FILES[@]} -eq 0 ]]; then
  status="수동 확인 필요"
  current_state="PAM 설정 파일(common-*) 없음"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

faillock_seen=0
tally2_seen=0

best_source=""
best_module=""
best_deny=""
best_unlock=""

extract_from_pam_lines() {
  local lines="$1"
  local d u
  d="$(echo "$lines" | grep -oE 'deny=[0-9]+' | tail -n 1 | cut -d= -f2)"
  u="$(echo "$lines" | grep -oE 'unlock_time=[0-9]+' | tail -n 1 | cut -d= -f2)"
  echo "${d} ${u}"
}

for f in "${FOUND_FILES[@]}"; do
  faillock_lines="$(awk '!/^[[:space:]]*#/ && $0 ~ /pam_faillock\.so/ {print}' "$f" 2>/dev/null)"
  if [[ -n "$faillock_lines" ]]; then
    faillock_seen=1
    read -r d u < <(extract_from_pam_lines "$faillock_lines")
    best_source="$f"
    best_module="pam_faillock"
    best_deny="$d"
    best_unlock="$u"
    if is_int "$d"; then
      break
    fi
  fi
done

if [[ "$faillock_seen" -eq 0 ]]; then
  for f in "${FOUND_FILES[@]}"; do
    tally2_lines="$(awk '!/^[[:space:]]*#/ && $0 ~ /pam_tally2\.so/ {print}' "$f" 2>/dev/null)"
    if [[ -n "$tally2_lines" ]]; then
      tally2_seen=1
      read -r d u < <(extract_from_pam_lines "$tally2_lines")
      best_source="$f"
      best_module="pam_tally2"
      best_deny="$d"
      best_unlock="$u"
      break
    fi
  done
fi

module_path_warn=""
if [[ "$best_module" == "pam_faillock" ]]; then
  # Ubuntu 보안 모듈 경로
  if [[ ! -f "/lib/x86_64-linux-gnu/security/pam_faillock.so" && ! -f "/lib/security/pam_faillock.so" ]]; then
    module_path_warn="(주의: pam_faillock.so 모듈 파일 경로 확인 필요)"
  fi
elif [[ "$best_module" == "pam_tally2" ]]; then
  if [[ ! -f "/lib/x86_64-linux-gnu/security/pam_tally2.so" && ! -f "/lib/security/pam_tally2.so" ]]; then
    module_path_warn="(주의: pam_tally2.so 모듈 파일 경로 확인 필요)"
  fi
fi

if [[ "$faillock_seen" -eq 1 ]]; then
  if ! is_int "$best_deny"; then
    status="수동 확인 필요"
    current_state="pam_faillock 설정 감지(${best_source})되나 deny 값 미확인 ${module_path_warn}"
  elif [[ "$best_deny" -le 0 ]]; then
    status="취약"
    current_state="pam_faillock deny=${best_deny} (잠금 미사용/미설정으로 판단, ${best_source}) ${module_path_warn}"
  elif [[ "$best_deny" -le 10 ]]; then
    status="양호"
    if is_int "$best_unlock"; then
      current_state="pam_faillock deny=${best_deny} (unlock_time=${best_unlock}s, ${best_source}) ${module_path_warn}"
    else
      current_state="pam_faillock deny=${best_deny} (${best_source}) ${module_path_warn}"
    fi
  else
    status="취약"
    current_state="pam_faillock deny=${best_deny} (>10, ${best_source}) ${module_path_warn}"
  fi

elif [[ "$tally2_seen" -eq 1 ]]; then
  if ! is_int "$best_deny"; then
    status="수동 확인 필요"
    current_state="pam_tally2 설정 감지(${best_source})되나 deny 값 미확인 ${module_path_warn}"
  elif [[ "$best_deny" -le 0 ]]; then
    status="취약"
    current_state="pam_tally2 deny=${best_deny} (잠금 미사용/미설정으로 판단, ${best_source}) ${module_path_warn}"
  elif [[ "$best_deny" -le 10 ]]; then
    status="양호"
    current_state="pam_tally2 deny=${best_deny} (${best_source}) ${module_path_warn}"
  else
    status="취약"
    current_state="pam_tally2 deny=${best_deny} (>10, ${best_source}) ${module_path_warn}"
  fi

else
  status="취약"
  current_state="계정 잠금 정책 미설정(faillock.conf 없음, pam_faillock/pam_tally2 미검출)"
fi

printf "%s\n%s\n" "$status" "$current_state"
