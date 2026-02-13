#!/bin/bash

################################################################################
# KISA 취약점 분석: U-59 (Rocky 9)
# 항목명: 안전한 SNMP 버전 사용
# 점검 내용: SNMP 서비스를 v3 이상으로 사용하는지 점검
# 판단 기준:
#   양호: SNMP 서비스를 v3 이상으로 사용하는 경우(= v1/v2c 비활성 + v3 사용자/권한 설정 확인)
#   취약: SNMP 서비스를 v2 이하로 사용하는 경우(= v1/v2c 설정 존재 또는 v3 설정 미확인 상태에서 구동)
# 위험도: 상
#
# 개선 포인트(오판 방지):
# - snmpd가 실제로 사용하는 설정 파일 경로를 systemd ExecStart에서 추출(-c 옵션)
# - include/includeFile/includeDir(Directory 등) 구문 존재 시 추가 파일까지 재귀적으로 파싱(최대 깊이 제한)
# - v1/v2c 키워드(rocommunity/rwcommunity/com2sec 등)와 v3 키워드(createUser/usmUser/rouser/rwuser 등) 모두 탐지
# - v1/v2c가 하나라도 발견되면 즉시 취약
# - v1/v2c가 없고 v3가 명확히 발견되면 양호
# - 둘 다 없으면 "점검불가" 또는 보수적으로 취약 처리 가능하나, 본 스크립트는 위험도(상)를 고려해 '취약'으로 처리
################################################################################

# 출력 규칙:
# 1행: STATUS (양호|취약|수동 확인 필요|점검 불가)
# 2행: CURRENT_STATE (요약 문자열)

status="양호"
current_state="SNMP 서비스 미사용 (N/A)"

service_unit="snmpd.service"
default_conf="/etc/snmp/snmpd.conf"

# 탐지 결과
v12_found=false
v3_found=false
v12_hits=()
v3_hits=()
checked_files=()
include_notice=false

# -----------------------------
# 0. systemctl/snmpd 존재 여부
# -----------------------------
if ! command -v systemctl >/dev/null 2>&1; then
  status="점검 불가"
  current_state="systemctl 명령어 없음(systemd 미사용 환경)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 1
fi

# 서비스 미구동이면 양호(버전 점검 불필요)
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

# ExecStart= 라인에서 -c <conf> 추출 시도
execstart="$(systemctl show -p ExecStart "$service_unit" 2>/dev/null | sed 's/^ExecStart=//')"
# ExecStart 형식이 복잡할 수 있어 " -c " 토큰 기반으로 단순 추출(안전하게 실패 허용)
conf_from_unit="$(echo "$execstart" | sed -n 's/.*[[:space:]]-c[[:space:]]\([^[:space:];]\+\).*/\1/p')"

if [[ -n "$conf_from_unit" ]]; then
  conf_file="$conf_from_unit"
fi

# 설정 파일 존재/권한 확인
if [[ ! -f "$conf_file" ]]; then
  status="점검 불가"
  current_state="SNMP 서비스 구동 중이나 설정 파일(${conf_file}) 미발견(ExecStart 기반)"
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
# 2. 재귀 파서(Include 추적)
# -----------------------------
# v1/v2c 관련 키워드(커뮤니티/매핑 기반)
v12_keywords=(
  "rocommunity" "rwcommunity" "rocommunity6" "rwcommunity6"
  "com2sec" "com2sec6" "community" "rwcommunityprefix" "rocommunityprefix"
)

# v3 관련 키워드(USM/User 기반)
v3_keywords=(
  "createUser" "usmUser" "rouser" "rwuser" "authuser" "privuser"
  "group" "access" "view" "authCommunity"  # 일부는 혼재 가능하지만 v3 구성에서 자주 등장
)

# 중복 파싱 방지
already_seen() {
  local f="$1"
  for x in "${checked_files[@]}"; do
    [[ "$x" == "$f" ]] && return 0
  done
  return 1
}

# 주석/공백 제거 (라인 단위)
read_conf_lines() {
  local f="$1"
  grep -vE '^[[:space:]]*#' "$f" 2>/dev/null | sed '/^[[:space:]]*$/d'
}

# include 지시어 추출 (간단/보수적)
# net-snmp snmpd.conf에서 "includeFile", "includeDir", "include" 등이 사용될 수 있음(환경별)
extract_includes() {
  local line="$1"

  # 토큰 1개 추출: includeFile <path>, includeDir <dir>, include <path>
  # 공백 여러 개 허용
  if echo "$line" | grep -qiE '^[[:space:]]*include(File|Dir)?[[:space:]]+'; then
    # 2번째 토큰을 경로로 간주
    echo "$line" | awk '{print $2}'
    return 0
  fi
  return 1
}

# 재귀 파싱(최대 깊이 제한)
parse_file() {
  local f="$1"
  local depth="$2"

  [[ "$depth" -gt 5 ]] && return 0  # 무한 include 방지

  # 절대/상대 경로 정리(상대는 현재 파일 디렉 기준으로 해석)
  if [[ "$f" != /* ]]; then
    base_dir="$(dirname "$current_parsing_file")"
    f="${base_dir}/${f}"
  fi

  # 존재/권한 체크
  [[ -f "$f" && -r "$f" ]] || return 0

  # 중복 방지
  if already_seen "$f"; then
    return 0
  fi
  checked_files+=("$f")

  local content
  content="$(read_conf_lines "$f")"

  # 키워드 탐지(라인 시작 기준으로 보수적)
  for kw in "${v12_keywords[@]}"; do
    if echo "$content" | grep -qEi "^[[:space:]]*${kw}([[:space:]]+|$)"; then
      v12_found=true
      v12_hits+=("${kw}@${f}")
    fi
  done

  for kw in "${v3_keywords[@]}"; do
    if echo "$content" | grep -qEi "^[[:space:]]*${kw}([[:space:]]+|$)"; then
      v3_found=true
      v3_hits+=("${kw}@${f}")
    fi
  done

  # include 추적
  while IFS= read -r line; do
    inc="$(extract_includes "$line" || true)"
    [[ -z "$inc" ]] && continue
    include_notice=true

    # includeDir인 경우 디렉 내 *.conf를 보수적으로 모두 파싱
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
# 3. 결과 판정 (위험도 상: 보수적으로)
# -----------------------------
# 3-1) v1/v2c 발견 시 즉시 취약
if [[ "$v12_found" == true ]]; then
  status="취약"
  # 발견 근거 요약(너무 길면 앞부분만)
  hit_str="$(printf "%s, " "${v12_hits[@]}")"
  hit_str="${hit_str%, }"
  current_state="SNMP 구동 중, v1/v2c 설정 흔적 발견: ${hit_str}"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# 3-2) v1/v2c는 없고 v3가 명확히 있으면 양호
if [[ "$v3_found" == true ]]; then
  status="양호"
  hit_str="$(printf "%s, " "${v3_hits[@]}")"
  hit_str="${hit_str%, }"
  files_str="$(printf "%s, " "${checked_files[@]}")"
  files_str="${files_str%, }"

  if [[ "$include_notice" == true ]]; then
    current_state="SNMP 구동 중, v1/v2c 미발견 & v3 설정 확인됨: ${hit_str} (검사파일: ${files_str})"
  else
    current_state="SNMP 구동 중, v1/v2c 미발견 & v3 설정 확인됨: ${hit_str}"
  fi

  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# 3-3) 둘 다 없으면: 설정 파일/구성이 표준이 아니거나, 다른 방식으로 구성됨
# 위험도(상) 항목이라 "점검 불가" 대신 보수적으로 취약 처리(운영정책에 따라 조정 가능)
status="취약"
files_str="$(printf "%s, " "${checked_files[@]}")"
files_str="${files_str%, }"
if [[ "$include_notice" == true ]]; then
  current_state="SNMP 구동 중이나 v3 설정 근거 미확인(보수적 취약 판정). 검사파일: ${files_str}"
else
  current_state="SNMP 구동 중이나 v3 설정(createUser/rouser 등) 미확인(보수적 취약 판정). 검사파일: ${files_str}"
fi

printf "%s\n%s\n" "$status" "$current_state"
