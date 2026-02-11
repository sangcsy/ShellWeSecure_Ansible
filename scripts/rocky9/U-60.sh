#!/bin/bash

################################################################################
# KISA 취약점 분석: U-60 (Rocky 9)
# 항목명: SNMP Community String 복잡성 설정
# 점검 내용: SNMP Community String 복잡성 설정 여부 점검
# 판단 기준:
#   양호:
#     - SNMP v1/v2c 사용 시:
#         1) 기본값(public/private) 미사용
#         2) (영문+숫자 포함) AND 길이 10자 이상
#         3) 또는 (영문+숫자+특수문자 포함) AND 길이 8자 이상
#     - SNMP v3 사용 시: 별도 인증(USM) 사용(이 항목은 Community String이 없으므로 양호로 분류)
#   취약:
#     - public/private 사용
#     - 영문+숫자 포함 10자 미만
#     - 영문+숫자+특수 포함 8자 미만
#
# 개선 포인트(오판 방지):
# - snmpd가 실제로 사용하는 설정 파일 경로를 systemd ExecStart에서 추출(-c 옵션)
# - include/includeFile/includeDir 구문 존재 시 추가 파일까지 재귀적으로 파싱(최대 깊이 제한)
# - v3 사용 흔적(createUser/usmUser/rouser/rwuser 등) 발견 시 community 미존재를 "양호(v3)"로 처리
# - v1/v2c 커뮤니티 추출:
#     * rocommunity/rwcommunity/rocommunity6/rwcommunity6: 2번째 토큰
#     * com2sec/com2sec6: 마지막 토큰(환경별 필드 이동 대비)
# - 복잡성 검사: 영문/숫자/특수 포함 여부를 각각 확인(길이만 보는 오판 제거)
################################################################################

# 출력 규칙:
# 1행: STATUS (양호|취약|수동 확인 필요|점검 불가)
# 2행: CURRENT_STATE (요약 문자열)

status="양호"
current_state="SNMP 서비스 미사용 (N/A)"

service_unit="snmpd.service"
default_conf="/etc/snmp/snmpd.conf"

# 탐지 결과
v3_found=false
v3_hits=()

communities=()
community_hits=()
checked_files=()
include_notice=false

vuln_found=false
reasons=()

# -----------------------------
# 0. 선행 체크
# -----------------------------
if ! command -v systemctl >/dev/null 2>&1; then
  status="점검 불가"
  current_state="systemctl 명령어 없음(systemd 미사용 환경)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 1
fi

# 서비스 미구동이면 양호
if ! systemctl is-active --quiet "$service_unit" 2>/dev/null; then
  status="양호"
  current_state="SNMP 서비스(${service_unit}) 미구동 (양호)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# -----------------------------
# 1. snmpd가 실제로 사용하는 설정 파일 추출(-c 옵션)
# -----------------------------
conf_file="$default_conf"
execstart="$(systemctl show -p ExecStart "$service_unit" 2>/dev/null | sed 's/^ExecStart=//')"
conf_from_unit="$(echo "$execstart" | sed -n 's/.*[[:space:]]-c[[:space:]]\([^[:space:];]\+\).*/\1/p')"
if [[ -n "$conf_from_unit" ]]; then
  conf_file="$conf_from_unit"
fi

if [[ ! -f "$conf_file" ]]; then
  status="점검 불가"
  current_state="SNMP 구동 중이나 설정 파일(${conf_file}) 미발견(ExecStart 기반)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 1
fi
if [[ ! -r "$conf_file" ]]; then
  status="점검 불가"
  current_state="설정 파일(${conf_file}) 읽기 권한 없음 - root(sudo)로 실행 필요"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 1
fi

# -----------------------------
# 2. 재귀 파싱 유틸
# -----------------------------
already_seen() {
  local f="$1"
  for x in "${checked_files[@]}"; do
    [[ "$x" == "$f" ]] && return 0
  done
  return 1
}

read_conf_lines() {
  # 주석/공백 제거
  grep -vE '^[[:space:]]*#' "$1" 2>/dev/null | sed '/^[[:space:]]*$/d'
}

extract_includes() {
  local line="$1"
  if echo "$line" | grep -qiE '^[[:space:]]*include(File|Dir)?[[:space:]]+'; then
    echo "$line" | awk '{print $2}'
    return 0
  fi
  return 1
}

# v3 흔적 키워드(커뮤니티 없이 운영되는 USM 기반)
v3_keywords=("createUser" "usmUser" "rouser" "rwuser" "authuser" "privuser")

# 커뮤니티 선언 키워드
comm_prefix_re='^[[:space:]]*(rocommunity|rwcommunity|rocommunity6|rwcommunity6)[[:space:]]+'
com2sec_prefix_re='^[[:space:]]*(com2sec|com2sec6)[[:space:]]+'

parse_file() {
  local f="$1"
  local depth="$2"
  [[ "$depth" -gt 5 ]] && return 0

  # 상대경로면 현재 파일 디렉 기준
  if [[ "$f" != /* ]]; then
    base_dir="$(dirname "$current_parsing_file")"
    f="${base_dir}/${f}"
  fi

  [[ -f "$f" && -r "$f" ]] || return 0

  if already_seen "$f"; then
    return 0
  fi
  checked_files+=("$f")

  local content line inc
  content="$(read_conf_lines "$f")"

  # v3 키워드 탐지
  for kw in "${v3_keywords[@]}"; do
    if echo "$content" | grep -qEi "^[[:space:]]*${kw}([[:space:]]+|$)"; then
      v3_found=true
      v3_hits+=("${kw}@${f}")
    fi
  done

  # 커뮤니티 추출
  while IFS= read -r line; do
    # rocommunity 계열: 2번째 토큰이 커뮤니티(공백 없는 커뮤니티 기준)
    if echo "$line" | grep -qE "$comm_prefix_re"; then
      comm="$(echo "$line" | awk '{print $2}')"
      if [[ -n "$comm" ]]; then
        communities+=("$comm")
        community_hits+=("${comm}@${f}")
      fi
      continue
    fi

    # com2sec 계열: 마지막 토큰을 커뮤니티로 간주(필드 이동/IPv6 대비)
    if echo "$line" | grep -qE "$com2sec_prefix_re"; then
      comm="$(echo "$line" | awk '{print $NF}')"
      if [[ -n "$comm" ]]; then
        communities+=("$comm")
        community_hits+=("${comm}@${f}")
      fi
      continue
    fi

    # include 추적
    inc="$(extract_includes "$line" || true)"
    [[ -z "$inc" ]] && continue
    include_notice=true

    if echo "$line" | grep -qiE '^[[:space:]]*includeDir[[:space:]]+'; then
      if [[ -d "$inc" ]]; then
        for cf in "$inc"/*; do
          [[ -f "$cf" && -r "$cf" ]] && current_parsing_file="$f" parse_file "$cf" $((depth+1))
        done
      fi
    else
      current_parsing_file="$f"
      parse_file "$inc" $((depth+1))
    fi
  done <<< "$content"
}

current_parsing_file="$conf_file"
parse_file "$conf_file" 0

# -----------------------------
# 3. 커뮤니티 목록 정리(중복 제거)
# -----------------------------
unique_communities=()
if [[ ${#communities[@]} -gt 0 ]]; then
  mapfile -t unique_communities < <(printf "%s\n" "${communities[@]}" | sort -u)
fi

# -----------------------------
# 4. 판정 로직
# -----------------------------
# 4-1) 커뮤니티가 없고 v3 흔적이 있으면: v3 사용으로 양호 처리
if [[ ${#unique_communities[@]} -eq 0 ]]; then
  if [[ "$v3_found" == true ]]; then
    status="양호"
    hit_str="$(printf "%s, " "${v3_hits[@]}")"; hit_str="${hit_str%, }"
    current_state="SNMP 구동 중, v1/v2c Community String 미사용 & v3(USM) 설정 확인됨: ${hit_str}"
    printf "%s\n%s\n" "$status" "$current_state"
    exit 0
  fi

  # 커뮤니티도 없고 v3도 안 보이면: 설정 분산/비표준 가능성 → 수동 확인 필요
  status="수동 확인 필요"
  files_str="$(printf "%s, " "${checked_files[@]}")"; files_str="${files_str%, }"
  current_state="SNMP 구동 중이나 Community String/v3(USM) 설정 근거 미확인(Include/다른 설정경로 가능). 검사파일: ${files_str}"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# 4-2) 커뮤니티가 존재하면(v1/v2c 사용) 복잡성 검사 수행
for comm in "${unique_communities[@]}"; do
  # 기본값 체크(대소문자 무시)
  comm_lc="$(echo "$comm" | tr '[:upper:]' '[:lower:]')"
  if [[ "$comm_lc" == "public" || "$comm_lc" == "private" ]]; then
    vuln_found=true
    reasons+=("기본값(${comm}) 사용")
    continue
  fi

  len=${#comm}

  # 포함 여부 검사
  has_alpha=false
  has_digit=false
  has_special=false

  echo "$comm" | grep -qE '[A-Za-z]' && has_alpha=true
  echo "$comm" | grep -qE '[0-9]' && has_digit=true
  # 특수문자: 영문/숫자 외 문자가 하나라도 있으면 true
  echo "$comm" | grep -qE '[^A-Za-z0-9]' && has_special=true

  # 기준 적용:
  # - 영문+숫자 포함 AND 길이>=10  (특수 포함 여부와 무관하게 이 조건은 성립 가능)
  # - 영문+숫자+특수 포함 AND 길이>=8 (더 강한 조건)
  ok=false
  if [[ "$has_alpha" == true && "$has_digit" == true && "$has_special" == true ]]; then
    (( len >= 8 )) && ok=true
    if [[ "$ok" != true ]]; then
      vuln_found=true
      reasons+=("'$comm'(영문+숫자+특수, ${len}자) - 8자 이상 필요")
    fi
  elif [[ "$has_alpha" == true && "$has_digit" == true ]]; then
    (( len >= 10 )) && ok=true
    if [[ "$ok" != true ]]; then
      vuln_found=true
      reasons+=("'$comm'(영문+숫자, ${len}자) - 10자 이상 필요")
    fi
  else
    # 영문/숫자 필수 포함 조건 미충족
    vuln_found=true
    if [[ "$has_special" == true ]]; then
      reasons+=("'$comm' - 영문/숫자 포함 조건 미충족(구성 미흡)")
    else
      reasons+=("'$comm' - 영문+숫자 조합 조건 미충족(구성 미흡)")
    fi
  fi
done

# -----------------------------
# 5. 결과 출력
# -----------------------------
if [[ "$vuln_found" == true ]]; then
  status="취약"
  msg="$(printf "%s, " "${reasons[@]}")"; msg="${msg%, }"
  current_state="Community String 복잡성 미흡: ${msg}"
else
  status="양호"
  current_state="모든 Community String이 복잡성 기준(구성요건 및 길이요건) 만족함"
fi

printf "%s\n%s\n" "$status" "$current_state"
