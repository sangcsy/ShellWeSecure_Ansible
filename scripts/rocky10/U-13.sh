#!/bin/bash

################################################################################
# KISA 취약점 분석: U-13
# 항목명: 안전한 비밀번호 암호화 알고리즘 사용
# 점검 내용:
#   1) /etc/shadow 의 해시 접두어로 실제 사용 알고리즘 확인
#   2) /etc/login.defs 의 ENCRYPT_METHOD(기본 암호 알고리즘) 설정값 확인
# 판단 기준(가이드):
#   양호 : SHA-2 이상 알고리즘 사용(SHA-256=$5, SHA-512=$6, yescrypt=$y)
#   취약 : 취약한 알고리즘 사용(MD5=$1 등)
#   수동 확인 필요 : 알고리즘 식별 불가(외부 인증/특수 포맷 등)
# 위험도: 중
################################################################################

# 출력 규칙:
# 1번째 줄: STATUS (양호|취약|수동 확인 필요|점검 불가)
# 2번째 줄: CURRENT_STATE (요약 문자열)

status="양호"
current_state="비밀번호 암호화 알고리즘 점검"

SHADOW_FILE="/etc/shadow"
LOGIN_DEFS="/etc/login.defs"

# 0) 파일 접근성 확인(개별 항목에서 root 권한 체크는 제거)
if [[ ! -r "$SHADOW_FILE" ]]; then
  status="점검 불가"
  current_state="/etc/shadow 읽기 불가(상위 실행 환경에서 root 권한 필요)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

MD5_ACCOUNTS=()
DES_ACCOUNTS=()
SHA256_ACCOUNTS=()
SHA512_ACCOUNTS=()
YESCRYPT_ACCOUNTS=()
UNKNOWN_ACCOUNTS=()

# 잠금/비활성 계정(판정에서 제외, 참고로만 카운트)
SPECIAL_COUNT=0

while IFS=':' read -r user pass _; do
  [[ -z "$user" ]] && continue

  # 잠김/비활성/비밀번호 미설정 계정은 "활성 해시"가 아니므로 판정 제외
  if [[ "$pass" == "!" || "$pass" == "*" || "$pass" == "!!" || "$pass" == "*!" || -z "$pass" ]]; then
    ((SPECIAL_COUNT++))
    continue
  fi

  # 알고리즘 판정(가이드: $1=MD5, $5=SHA-256, $6=SHA-512, $y=yescrypt)
  if [[ "$pass" =~ ^\$1\$ ]]; then
    MD5_ACCOUNTS+=("$user")
  elif [[ "$pass" =~ ^\$5\$ ]]; then
    SHA256_ACCOUNTS+=("$user")
  elif [[ "$pass" =~ ^\$6\$ ]]; then
    SHA512_ACCOUNTS+=("$user")
  elif [[ "$pass" =~ ^\$y\$ ]]; then
    YESCRYPT_ACCOUNTS+=("$user")
  # DES: 13자리 crypt(구형). 일부 환경에서 더 긴 변형이 있을 수 있어 13자리만 보수적으로 탐지
  elif [[ "$pass" =~ ^[A-Za-z0-9./]{13}$ ]]; then
    DES_ACCOUNTS+=("$user")
  else
    UNKNOWN_ACCOUNTS+=("$user")
  fi
done < "$SHADOW_FILE"

VULN_COUNT=$((${#MD5_ACCOUNTS[@]} + ${#DES_ACCOUNTS[@]}))
UNKNOWN_COUNT=${#UNKNOWN_ACCOUNTS[@]}
SAFE_COUNT=$((${#SHA256_ACCOUNTS[@]} + ${#SHA512_ACCOUNTS[@]} + ${#YESCRYPT_ACCOUNTS[@]}))

# 정책 설정 확인: ENCRYPT_METHOD (기본 암호 알고리즘)
ENCRYPT_METHOD=""
ENCRYPT_METHOD_NORM=""
ENCRYPT_METHOD_SAFE=false
ENCRYPT_METHOD_WEAK=false
if [[ -r "$LOGIN_DEFS" ]]; then
  ENCRYPT_METHOD="$(awk '!/^[[:space:]]*#/ && $1=="ENCRYPT_METHOD"{print $2; exit}' "$LOGIN_DEFS" 2>/dev/null)"
  ENCRYPT_METHOD_NORM="$(echo "$ENCRYPT_METHOD" | tr '[:lower:]' '[:upper:]')"
fi

case "$ENCRYPT_METHOD_NORM" in
  SHA256|SHA512|YESCRYPT)
    ENCRYPT_METHOD_SAFE=true
    ;;
  MD5|DES|CRYPT|BIGCRYPT|BLOWFISH)
    ENCRYPT_METHOD_WEAK=true
    ;;
esac

# 최종 판정(가이드 준수: 취약 알고리즘 사용 시 취약, 식별 불가 시 수동 확인)
if [[ "$VULN_COUNT" -gt 0 ]]; then
  status="취약"
  msg=""
  if [[ ${#MD5_ACCOUNTS[@]} -gt 0 ]]; then
    msg="MD5(\$1): $(IFS=', '; echo "${MD5_ACCOUNTS[*]}")"
  fi
  if [[ ${#DES_ACCOUNTS[@]} -gt 0 ]]; then
    [[ -n "$msg" ]] && msg="${msg} / "
    msg="${msg}DES(crypt): $(IFS=', '; echo "${DES_ACCOUNTS[*]}")"
  fi
  current_state="취약한 암호화 알고리즘 사용 계정 존재: ${msg} (정책 변경 후 해당 계정 비밀번호 재설정 필요, ENCRYPT_METHOD=${ENCRYPT_METHOD:-미설정})"

elif [[ "$ENCRYPT_METHOD_WEAK" == true ]]; then
  status="취약"
  current_state="기본 암호화 알고리즘이 취약함: ENCRYPT_METHOD=${ENCRYPT_METHOD} (계정 해시는 현재 안전해도 신규/변경 비밀번호에 취약 알고리즘이 적용될 수 있음)"

elif [[ "$UNKNOWN_COUNT" -gt 0 ]]; then
  status="수동 확인 필요"
  current_state="암호화 알고리즘 식별 불가 계정 존재: $(IFS=', '; echo "${UNKNOWN_ACCOUNTS[*]}") (외부 인증/커스텀 해시 여부 확인, ENCRYPT_METHOD=${ENCRYPT_METHOD:-미설정})"

elif [[ -n "$ENCRYPT_METHOD" && "$ENCRYPT_METHOD_SAFE" != true ]]; then
  status="수동 확인 필요"
  current_state="ENCRYPT_METHOD=${ENCRYPT_METHOD} (미확인 알고리즘). 기본 암호 알고리즘 정책 확인 필요"

else
  status="양호"
  detail=""
  [[ ${#SHA256_ACCOUNTS[@]} -gt 0 ]] && detail="SHA-256(\$5) ${#SHA256_ACCOUNTS[@]}개"
  [[ ${#SHA512_ACCOUNTS[@]} -gt 0 ]] && detail="${detail:+$detail, }SHA-512(\$6) ${#SHA512_ACCOUNTS[@]}개"
  [[ ${#YESCRYPT_ACCOUNTS[@]} -gt 0 ]] && detail="${detail:+$detail, }yescrypt(\$y) ${#YESCRYPT_ACCOUNTS[@]}개"
  current_state="모든 활성 계정이 SHA-2 이상 알고리즘 사용 중 (${detail:-활성 해시 계정 0개}). (ENCRYPT_METHOD=${ENCRYPT_METHOD:-미설정}, 잠김/비활성 계정 ${SPECIAL_COUNT}개)"
fi

printf "%s\n%s\n" "$status" "$current_state"
