#!/bin/bash

################################################################################
# KISA 취약점 분석: U-57 (Ubuntu 24 전용)
# 항목명: Ftpusers 파일 설정
# 점검 내용: FTP 서비스에 root 계정 접근 제한 설정 여부 점검
# 판단 기준:
#   양호: root 계정 접속을 차단한 경우
#   취약: root 계정 접속을 허용한 경우
################################################################################
# 출력 규칙:
# 1번째 줄: STATUS (양호|취약|수동 확인 필요|점검 불가)
# 2번째 줄: CURRENT_STATE (요약 문자열)
################################################################################

status="양호"
current_state="FTP 서비스 미사용 (N/A)"

target_service=""

root_blocked=false
evidence=()

# -----------------------------
# 1) 검사 대상 선정 (Active > Enabled)  [Ubuntu: 설치여부에 묶지 않음]
# -----------------------------
is_running() {
  command -v systemctl >/dev/null 2>&1 || return 1
  systemctl is-active --quiet "${1}.service" 2>/dev/null
}
is_enabled() {
  command -v systemctl >/dev/null 2>&1 || return 1
  systemctl is-enabled --quiet "${1}.service" 2>/dev/null
}

if is_running "vsftpd"; then
  target_service="vsftpd"
elif is_running "proftpd"; then
  target_service="proftpd"
elif is_enabled "vsftpd"; then
  target_service="vsftpd"
elif is_enabled "proftpd"; then
  target_service="proftpd"
fi

# -----------------------------
# 2) 1차 판정 (서비스 미사용 시 양호)
# -----------------------------
if [[ -z "$target_service" ]]; then
  status="양호"
  current_state="FTP 서비스(vsftpd/proftpd) 미구동(active/enabled 아님)"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# -----------------------------
# 공통 함수
# -----------------------------
strip_comments() {
  grep -vE '^[[:space:]]*#' "$1" 2>/dev/null | sed '/^[[:space:]]*$/d'
}

file_has_root() {
  local f="$1"
  [[ -r "$f" ]] || return 2
  strip_comments "$f" | grep -qxw "root" && return 0 || return 1
}

get_kv() {
  local key="$1"
  local file="$2"
  local line
  line="$(strip_comments "$file" | grep -iE "^[[:space:]]*${key}[[:space:]]*=" | tail -n 1 || true)"
  [[ -z "$line" ]] && return 1
  echo "$line" | awk -F= '{print $2}' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//'
  return 0
}

# -----------------------------
# 3) vsftpd 점검 (경로 Ubuntu 맞춤)
# -----------------------------
check_vsftpd() {
  local pam_file="/etc/pam.d/vsftpd"
  local conf_file=""

  # Ubuntu에서 vsftpd.conf 위치는 /etc/vsftpd.conf 가 흔함
  if [[ -f "/etc/vsftpd.conf" ]]; then
    conf_file="/etc/vsftpd.conf"
  elif [[ -f "/etc/vsftpd/vsftpd.conf" ]]; then
    conf_file="/etc/vsftpd/vsftpd.conf"
  else
    conf_file="/etc/vsftpd.conf"
  fi

  local blocked=false

  # 3-1) PAM pam_listfile.so 기반 deny 파일 파싱
  if [[ -f "$pam_file" ]]; then
    if [[ ! -r "$pam_file" ]]; then
      evidence+=("vsftpd PAM($pam_file) 읽기권한 없음")
    else
      while IFS= read -r ln; do
        [[ "$ln" =~ ^[[:space:]]*# ]] && continue
        echo "$ln" | grep -qi 'pam_listfile\.so' || continue

        fpath="$(echo "$ln" | sed -n 's/.*file=\([^[:space:]]\+\).*/\1/p')"
        [[ -z "$fpath" ]] && continue

        if echo "$ln" | grep -qiE 'sense[[:space:]]*=[[:space:]]*deny'; then
          if [[ -f "$fpath" ]]; then
            file_has_root "$fpath"
            rc=$?
            if [[ $rc -eq 0 ]]; then
              blocked=true
              evidence+=("PAM deny list: ${fpath}에 root 존재")
            elif [[ $rc -eq 2 ]]; then
              evidence+=("PAM deny list: ${fpath} 읽기불가")
            fi
          else
            evidence+=("PAM deny list 파일 미존재: $fpath")
          fi
        fi
      done < "$pam_file"
    fi
  else
    evidence+=("vsftpd PAM 파일 미존재: $pam_file")
  fi

  # 3-2) vsftpd userlist 기능 해석
  if [[ -f "$conf_file" && -r "$conf_file" ]]; then
    userlist_enable="$(get_kv "userlist_enable" "$conf_file" || true)"
    userlist_deny="$(get_kv "userlist_deny" "$conf_file" || true)"
    userlist_file="$(get_kv "userlist_file" "$conf_file" || true)"

    [[ -z "$userlist_enable" ]] && userlist_enable="NO"
    [[ -z "$userlist_deny" ]] && userlist_deny="YES"
    [[ -z "$userlist_file" ]] && userlist_file="/etc/vsftpd/user_list"

    if echo "$userlist_enable" | grep -qiE '^YES$'; then
      if [[ -f "$userlist_file" ]]; then
        file_has_root "$userlist_file"
        rc=$?
        if [[ $rc -eq 2 ]]; then
          evidence+=("user_list 파일 읽기불가: $userlist_file")
        elif [[ $rc -eq 0 ]]; then
          if echo "$userlist_deny" | grep -qiE '^YES$'; then
            blocked=true
            evidence+=("vsftpd userlist_deny=YES: ${userlist_file}에 root 존재(차단)")
          else
            evidence+=("vsftpd userlist_deny=NO(허용목록): ${userlist_file}에 root 존재(허용 위험)")
          fi
        else
          if echo "$userlist_deny" | grep -qiE '^NO$'; then
            blocked=true
            evidence+=("vsftpd userlist_deny=NO(허용목록): root가 목록에 없음(차단)")
          fi
        fi
      else
        evidence+=("userlist_enable=YES이나 userlist_file 미존재: $userlist_file")
      fi
    fi
  else
    if [[ -f "$conf_file" && ! -r "$conf_file" ]]; then
      evidence+=("vsftpd 설정($conf_file) 읽기권한 없음")
    else
      evidence+=("vsftpd 설정 파일 미존재: $conf_file")
    fi
  fi

  [[ "$blocked" == true ]]
}

# -----------------------------
# 4) proftpd 점검 (Ubuntu 경로 포함)
# -----------------------------
check_proftpd() {
  local blocked=false

  # 4-1) ftpusers 파일 기반 차단 확인
  local candidates=("/etc/ftpusers" "/etc/ftpd/ftpusers")
  for f in "${candidates[@]}"; do
    if [[ -f "$f" ]]; then
      file_has_root "$f"
      rc=$?
      if [[ $rc -eq 0 ]]; then
        blocked=true
        evidence+=("ftpusers: ${f}에 root 존재(차단)")
      elif [[ $rc -eq 2 ]]; then
        evidence+=("ftpusers: ${f} 읽기불가")
      fi
    fi
  done

  # 4-2) RootLogin 설정(주석 제외 + 마지막 유효값)
  local conf_file=""
  if [[ -f "/etc/proftpd/proftpd.conf" ]]; then
    conf_file="/etc/proftpd/proftpd.conf"
  else
    conf_file="/etc/proftpd.conf"
  fi

  if [[ -f "$conf_file" ]]; then
    if [[ ! -r "$conf_file" ]]; then
      evidence+=("proftpd 설정($conf_file) 읽기권한 없음")
    else
      last_rootlogin="$(strip_comments "$conf_file" | grep -iE '^[[:space:]]*RootLogin[[:space:]]+' | tail -n 1 | awk '{print $2}' || true)"
      if [[ -n "$last_rootlogin" ]]; then
        if echo "$last_rootlogin" | grep -qiE '^off$'; then
          blocked=true
          evidence+=("proftpd: RootLogin off(마지막 유효값)")
        elif echo "$last_rootlogin" | grep -qiE '^on$'; then
          evidence+=("proftpd: RootLogin on(마지막 유효값, 허용 위험)")
        else
          evidence+=("proftpd: RootLogin 값 확인 필요($last_rootlogin)")
        fi
      fi

      if strip_comments "$conf_file" | grep -qiE '^[[:space:]]*Include'; then
        evidence+=("proftpd: Include 사용(추가 설정 파일에 RootLogin/ftpusers 정책 존재 가능)")
      fi
    fi
  else
    evidence+=("proftpd 설정 파일 미존재: $conf_file")
  fi

  [[ "$blocked" == true ]]
}

# -----------------------------
# 5) 서비스별 점검 실행
# -----------------------------
if [[ "$target_service" == "vsftpd" ]]; then
  if check_vsftpd; then root_blocked=true; else root_blocked=false; fi
elif [[ "$target_service" == "proftpd" ]]; then
  if check_proftpd; then root_blocked=true; else root_blocked=false; fi
fi

# -----------------------------
# 6) 결과 출력
# -----------------------------
evidence_str=""
if [[ ${#evidence[@]} -gt 0 ]]; then
  evidence_str="$(printf "%s; " "${evidence[@]}" | sed 's/; $//')"
fi

if [[ "$root_blocked" == true ]]; then
  status="양호"
  if [[ -n "$evidence_str" ]]; then
    current_state="${target_service} 활성 상태, root 차단 근거 확인됨: ${evidence_str}"
  else
    current_state="${target_service} 활성 상태, root 차단 설정 확인됨"
  fi
else
  status="취약"
  if [[ -n "$evidence_str" ]]; then
    current_state="${target_service} 활성 상태, root 차단 근거 미흡/미확인: ${evidence_str}"
  else
    current_state="${target_service} 활성 상태, root 차단 설정 미확인(접속 허용 가능)"
  fi
fi

printf "%s\n%s\n" "$status" "$current_state"
exit 0
