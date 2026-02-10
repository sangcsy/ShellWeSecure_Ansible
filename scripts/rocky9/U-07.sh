#!/bin/bash

################################################################################
# KISA 취약점 분석: U-07
# 항목명: 불필요한 계정 제거
#
# 점검 기준(KISA):
#   양호 : 불필요한 계정이 존재하지 않는 경우
#   취약 : 불필요한 계정이 존재하는 경우
#
# 중요 가이드 주의사항:
#   /etc/passwd에서 계정 앞에 '#'을 붙여도 주석이 아님
#   -> '#test:x:1001:...' 은 실제 계정
#
# 자동 점검 해석 기준:
#   - '#로 시작하는 계정' 발견 → 즉시 취약
#   - 로그인 가능 + 장기 미사용 계정 → 취약
#   - 로그인 가능 계정만 존재 → 수동 확인 필요
#   - 로그인 가능 계정 없음 → 양호
################################################################################

status="수동 확인 필요"
current_state="불필요 계정 점검"

PASSWD_FILE="/etc/passwd"
LOGIN_DEFS="/etc/login.defs"
INACTIVE_DAYS=90   # 조직 정책 기준 (필요 시 조정)

# root 권한 확인
if [[ $EUID -ne 0 ]]; then
  printf "점검 불가\nroot 권한 필요(sudo로 실행)\n"
  exit 0
fi

if [[ ! -f "$PASSWD_FILE" ]]; then
  printf "수동 확인 필요\n/etc/passwd 파일이 존재하지 않음\n"
  exit 0
fi

# UID_MIN 확인 (없으면 1000)
UID_MIN="$(awk '/^[[:space:]]*UID_MIN/{print $2}' "$LOGIN_DEFS" 2>/dev/null | tail -1)"
[[ "$UID_MIN" =~ ^[0-9]+$ ]] || UID_MIN=1000

is_nologin_shell() {
  case "$1" in
    ""|"/usr/sbin/nologin"|"/sbin/nologin"|"/bin/false"|"/usr/bin/false") return 0 ;;
    *) return 1 ;;
  esac
}

is_int() { [[ "$1" =~ ^[0-9]+$ ]]; }

LOGINABLE_USERS=()
HASH_PREFIX_USERS=()

# passwd 파싱
while IFS=':' read -r user _ uid _ _ _ shell; do
  [[ -z "$user" ]] && continue
  [[ "$user" == "root" ]] && continue

  # 🔴 가이드 핵심: '#계정'은 주석이 아니라 실제 계정
  if [[ "$user" =~ ^# ]]; then
    HASH_PREFIX_USERS+=("${user}(주석처리된계정)")
    continue
  fi

  [[ ! "$uid" =~ ^[0-9]+$ ]] && continue
  is_nologin_shell "$shell" && continue

  LOGINABLE_USERS+=("$user")
done < "$PASSWD_FILE"

# 1️⃣ '#계정' 발견 → 즉시 취약
if [[ ${#HASH_PREFIX_USERS[@]} -gt 0 ]]; then
  list=$(IFS=', '; echo "${HASH_PREFIX_USERS[*]}")
  printf "취약\n/etc/passwd에 '#'로 시작하는 계정 존재: %s (계정 제거 필요)\n" "$list"
  exit 0
fi

# 2️⃣ 로그인 가능 계정 없음 → 양호
if [[ ${#LOGINABLE_USERS[@]} -eq 0 ]]; then
  printf "양호\n로그인 가능한 계정 없음(root 제외)\n"
  exit 0
fi

NOW_EPOCH="$(date +%s)"
INACTIVE_USERS=()
NEVER_USERS=()

# lastlog 기반 점검
if command -v lastlog >/dev/null 2>&1 && is_int "$NOW_EPOCH"; then
  for u in "${LOGINABLE_USERS[@]}"; do
    line="$(lastlog -u "$u" 2>/dev/null | tail -n 1)"

    if echo "$line" | grep -q "Never logged in"; then
      NEVER_USERS+=("$u(Never)")
      continue
    fi

    # ✅ 날짜 파싱 로직 (오타/누락 수정 완료)
    dt="$(echo "$line" | awk '
      {
        for(i=1;i<=NF;i++){
          if($i ~ /^[A-Za-z]{3}$/){
            m=$i; d=$(i+1); y=$(i+2);
            break
          }
        }
        if(m!=""){print m" "d" "y}
      }'
    )"

    if [[ -n "$dt" ]]; then
      t="$(date -d "$dt" +%s 2>/dev/null || echo "")"
      if is_int "$t"; then
        age_days=$(( (NOW_EPOCH - t) / 86400 ))
        if [[ "$age_days" -ge "$INACTIVE_DAYS" ]]; then
          INACTIVE_USERS+=("$u(${age_days}d)")
        fi
      fi
    fi
  done
else
  # last 기반 대체 점검
  for u in "${LOGINABLE_USERS[@]}"; do
    if ! last | awk -v usr="$u" '$1==usr{found=1} END{exit(found?0:1)}'; then
      NEVER_USERS+=("$u(last기록없음)")
    fi
  done
fi

# 최종 판정
if [[ ${#INACTIVE_USERS[@]} -gt 0 || ${#NEVER_USERS[@]} -gt 0 ]]; then
  a="$(IFS=', '; echo "${INACTIVE_USERS[*]}")"
  b="$(IFS=', '; echo "${NEVER_USERS[*]}")"

  if [[ -n "$a" && -n "$b" ]]; then
    printf "취약\n장기 미사용 계정(%dd 이상): %s; 미접속 계정: %s\n" "$INACTIVE_DAYS" "$a" "$b"
  elif [[ -n "$a" ]]; then
    printf "취약\n장기 미사용 계정(%dd 이상): %s\n" "$INACTIVE_DAYS" "$a"
  else
    printf "취약\n미접속 계정 발견: %s\n" "$b"
  fi
else
  printf "수동 확인 필요\n로그인 가능 계정 %d개 존재 — 업무 필요성/퇴직 여부 확인 필요\n" "${#LOGINABLE_USERS[@]}"
fi
