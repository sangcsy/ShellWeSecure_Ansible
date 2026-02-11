#!/bin/bash

################################################################################
# KISA 취약점 분석: U-56 (Rocky 9)
# 항목명: FTP 서비스 접근 제어 설정
# 점검 내용: FTP 서비스에 비인가자의 접근 가능 여부 점검
# 판단 기준:
#   양호: 특정 IP주소 또는 호스트에서만 FTP 서버에 접속할 수 있도록 접근 제어 설정을 적용한 경우
#   취약: FTP 서버에 접근 제어 설정을 적용하지 않은 경우
# 위험도: 하
#
# 개선 포인트(정확도 향상):
# - vsftpd: tcp_wrappers=YES만으로 양호 판정하지 않고,
#           /etc/hosts.allow에 "특정 IP/호스트 허용(Allowlist)" 존재를 필수로 확인
#           (가능하면 /etc/hosts.deny 기본 차단도 함께 확인)
# - proftpd: <Limit LOGIN> 블록에서 Allow/Deny 키워드만 보는 약식 판정 제거
#           "Allow from all" 같은 전면허용은 취약 처리
#           "Allow from <특정 대상>"가 존재해야 양호 처리
# - 서비스 활성 판정: systemctl is-active/is-enabled 위주로 명확화
################################################################################

status="양호"
current_state="FTP 서비스 미사용 (N/A)"

# 내부 변수
vsftpd_installed=false
proftpd_installed=false
target_service=""
conf_file=""
access_control_found=false

# -----------------------------
# 1. 패키지 설치 여부 확인
# -----------------------------
if rpm -qa 2>/dev/null | grep -qiE '^vsftpd(-|$)'; then
  vsftpd_installed=true
fi
if rpm -qa 2>/dev/null | grep -qiE '^proftpd(-|$)'; then
  proftpd_installed=true
fi

# -----------------------------
# 2. 검사 대상 선정 (Active > Enabled)
# -----------------------------
is_running() {
  local svc_name="$1"
  systemctl is-active --quiet "${svc_name}.service" 2>/dev/null
}
is_enabled() {
  local svc_name="$1"
  systemctl is-enabled --quiet "${svc_name}.service" 2>/dev/null
}

if [[ "$vsftpd_installed" == true ]] && is_running "vsftpd"; then
  target_service="vsftpd"
  conf_file="/etc/vsftpd/vsftpd.conf"
elif [[ "$proftpd_installed" == true ]] && is_running "proftpd"; then
  target_service="proftpd"
  conf_file="/etc/proftpd.conf"
elif [[ "$vsftpd_installed" == true ]] && is_enabled "vsftpd"; then
  target_service="vsftpd"
  conf_file="/etc/vsftpd/vsftpd.conf"
elif [[ "$proftpd_installed" == true ]] && is_enabled "proftpd"; then
  target_service="proftpd"
  conf_file="/etc/proftpd.conf"
fi

# -----------------------------
# 3. 1차 판정 (서비스 미사용 시 양호)
# -----------------------------
if [[ -z "$target_service" ]]; then
  if [[ "$vsftpd_installed" == true || "$proftpd_installed" == true ]]; then
    status="양호"
    current_state="FTP 패키지는 설치됨, 서비스는 비활성화 상태"
  else
    status="양호"
    current_state="FTP 서비스 미설치 및 미구동"
  fi
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# -----------------------------
# 4. 권한 및 파일 존재 여부 선행 체크
# -----------------------------
if [[ ! -f "$conf_file" ]]; then
  status="취약"
  current_state="${target_service} 활성 상태이나 설정 파일($conf_file) 미발견"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

if [[ ! -r "$conf_file" ]]; then
  status="점검불가"
  current_state="설정 파일($conf_file) 읽기 권한 없음 - root(sudo)로 실행 필요"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 1
fi

# 주석/공백 라인 제거한 설정 내용
conf_content="$(grep -vE '^[[:space:]]*#' "$conf_file" | sed '/^[[:space:]]*$/d')"

# -----------------------------
# 5. 접근 제어 설정 점검
# -----------------------------
# 보조 함수: hosts.allow/deny에서 특정 IP/호스트 allowlist 존재 여부 판단
# - U-56 기준상 "특정 IP/호스트만 허용"이 핵심이므로 allow 규칙이 필수
# - 단, 아래 로직은 "설정 존재" 점검이며 네트워크 레벨(firewalld/iptables)까지는 포함하지 않음

strip_comments() {
  # tcp_wrappers 파일은 # 주석이 일반적
  grep -vE '^[[:space:]]*#' "$1" 2>/dev/null | sed '/^[[:space:]]*$/d'
}

# "특정 대상"인지 판별: all/ALL 같은 전면 허용/차단은 제외하고,
# 실제 IP/대역/호스트 토큰이 있는지 확인(대략적)
has_specific_target_token() {
  local line="$1"
  # 콜론 이후 부분(클라이언트 리스트) 추출
  local clients
  clients="$(printf "%s" "$line" | awk -F: '{print $2}')"
  clients="$(echo "$clients" | tr -d '[:space:]')"

  # 빈 값이면 실패
  [[ -z "$clients" ]] && return 1

  # 전면 허용/차단 토큰만 있으면 실패
  # (ALL, ALL EXCEPT ..., LOCAL은 환경에 따라 다르지만,
  #  U-56 "특정 IP/호스트만"의 보수적 판정으로 all계열은 제외)
  if echo "$clients" | grep -qiE '^(ALL|all)$'; then
    return 1
  fi
  if echo "$clients" | grep -qiE '^(ALL|all)(,|$)'; then
    # ALL이 포함되어 있으면 "특정만"이라고 보기 어려움
    return 1
  fi

  # IP(대략), CIDR, 대역/호스트 문자열이 하나라도 있으면 특정 대상으로 간주
  # - IP: 1.2.3.4
  # - CIDR: 1.2.3.0/24
  # - 호스트: example.com / host123
  if echo "$clients" | grep -qE '([0-9]{1,3}\.){3}[0-9]{1,3}(/([0-9]|[1-2][0-9]|3[0-2]))?'; then
    return 0
  fi
  if echo "$clients" | grep -qE '[A-Za-z0-9._-]+'; then
    # 최소 1개의 호스트 토큰 존재(ALL 제외는 위에서 처리)
    return 0
  fi

  return 1
}

# vsftpd: tcp_wrappers + hosts.allow 기반 allowlist 확인
check_vsftpd_access_control() {
  local wrappers_on=false
  local allow_ok=false
  local deny_ok=false

  if echo "$conf_content" | grep -iqE '^[[:space:]]*tcp_wrappers[[:space:]]*=[[:space:]]*YES([[:space:]]*$|[[:space:]]+)'; then
    wrappers_on=true
  fi

  # tcp_wrappers가 꺼져 있으면 이 경로로는 접근제어라고 보기 어려움
  if [[ "$wrappers_on" != true ]]; then
    return 1
  fi

  # hosts.allow: vsftpd 또는 ALL에 대해 "특정 대상" 허용이 있어야 양호
  if [[ -f /etc/hosts.allow ]]; then
    local allow_content
    allow_content="$(strip_comments /etc/hosts.allow)"
    # vsftpd: 또는 ALL: 라인이 있고, 그 라인의 클라이언트가 특정 대상이면 OK
    while IFS= read -r line; do
      # 서비스 매칭 (vsftpd 또는 ALL)
      if echo "$line" | grep -iqE '^(vsftpd|ALL)[[:space:]]*:'; then
        if has_specific_target_token "$line"; then
          allow_ok=true
          break
        fi
      fi
    done <<< "$allow_content"
  fi

  # hosts.deny: 기본 차단(ALL:ALL 또는 vsftpd:ALL)이 있으면 더 강한 통제
  # (deny가 없어도 allow만으로도 "특정만 허용"이라고 주장할 수 있으나,
  #  보수적으로는 deny도 함께 있으면 신뢰도를 올림)
  if [[ -f /etc/hosts.deny ]]; then
    local deny_content
    deny_content="$(strip_comments /etc/hosts.deny)"
    if echo "$deny_content" | grep -iqE '^(ALL|vsftpd)[[:space:]]*:[[:space:]]*ALL([[:space:]]*$|[[:space:]]+)'; then
      deny_ok=true
    fi
  fi

  # U-56 핵심은 allowlist이므로 allow_ok가 true면 접근제어 "있음"으로 간주
  # (deny_ok는 상태 설명에만 반영)
  if [[ "$allow_ok" == true ]]; then
    # deny_ok 값은 전역 설명에 활용하기 위해 echo로 반환
    [[ "$deny_ok" == true ]] && return 0 || return 0
  fi

  return 1
}

# proftpd: <Limit LOGIN> 블록에서 "특정 대상만 Allow"인지 판정
check_proftpd_access_control() {
  # 주의: proftpd.conf는 Include로 분산될 수 있음.
  # 이 스크립트는 단일 파일 내 간단 판정만 수행(정확도는 제한).
  local in_limit=0
  local saw_allow_specific=false
  local saw_allow_all=false

  # 라인 단위로 파싱
  while IFS= read -r line; do
    # 공백 정리/소문자 판정용
    l="$(echo "$line" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    [[ -z "$l" ]] && continue

    if echo "$l" | grep -iqE '^<Limit[[:space:]]+LOGIN>'; then
      in_limit=1
      continue
    fi
    if [[ $in_limit -eq 1 ]] && echo "$l" | grep -iqE '^</Limit>'; then
      # Limit LOGIN 블록 종료: 여기까지 판단
      break
    fi

    if [[ $in_limit -eq 1 ]]; then
      # 전면 허용 케이스: Allow from all
      if echo "$l" | grep -iqE '^Allow[[:space:]]+from[[:space:]]+all([[:space:]]*$)'; then
        saw_allow_all=true
      fi

      # 특정 허용 케이스: Allow from <token> (all 제외)
      if echo "$l" | grep -iqE '^Allow[[:space:]]+from[[:space:]]+'; then
        # Allow from 뒤 토큰 추출
        token="$(echo "$l" | sed -n 's/^Allow[[:space:]]\+from[[:space:]]\+//Ip')"
        token="$(echo "$token" | awk '{print $1}')"
        if [[ -n "$token" ]] && ! echo "$token" | grep -qiE '^(all|ALL)$'; then
          # IP/CIDR/호스트 형태면 특정 대상으로 간주
          if echo "$token" | grep -qE '([0-9]{1,3}\.){3}[0-9]{1,3}(/([0-9]|[1-2][0-9]|3[0-2]))?' || \
             echo "$token" | grep -qE '^[A-Za-z0-9._-]+$'; then
            saw_allow_specific=true
          fi
        fi
      fi
    fi
  done <<< "$conf_content"

  # U-56 기준: 특정 대상만 허용이어야 양호
  # - Allow from all 이 있으면 취약(또는 최소 미흡)
  # - 특정 대상 Allow가 있으면 양호(단, all이 같이 있으면 미흡으로 취급)
  if [[ "$saw_allow_all" == true ]]; then
    return 1
  fi
  if [[ "$saw_allow_specific" == true ]]; then
    return 0
  fi

  return 1
}

# 실제 점검 수행
extra_note=""

if [[ "$target_service" == "vsftpd" ]]; then
  if check_vsftpd_access_control; then
    access_control_found=true
    # deny 상태 참고 설명
    if [[ -f /etc/hosts.deny ]] && strip_comments /etc/hosts.deny | grep -iqE '^(ALL|vsftpd)[[:space:]]*:[[:space:]]*ALL'; then
      extra_note="(hosts.allow allowlist + hosts.deny 기본 차단)"
    else
      extra_note="(hosts.allow allowlist 확인됨 / hosts.deny 기본 차단은 미확인)"
    fi
  fi

elif [[ "$target_service" == "proftpd" ]]; then
  if check_proftpd_access_control; then
    access_control_found=true
    extra_note="(<Limit LOGIN>에서 특정 대상 Allow 확인)"
  fi
fi

# -----------------------------
# 6. 결과 판정
# -----------------------------
if [[ "$access_control_found" == true ]]; then
  status="양호"
  current_state="${target_service} 활성 상태, IP/Host 기반 접근 제어 설정 확인됨 ${extra_note}"
else
  status="취약"
  if [[ "$target_service" == "vsftpd" ]]; then
    current_state="${target_service} 활성 상태, 접근 제어 미흡: tcp_wrappers/hosts.allow allowlist(특정 IP/Host) 미확인"
  else
    current_state="${target_service} 활성 상태, 접근 제어 미흡: <Limit LOGIN>에서 특정 IP/Host Allow 규칙 미확인"
  fi
fi

# -----------------------------
# 7. 최종 출력
# -----------------------------
printf "%s\n%s\n" "$status" "$current_state"
