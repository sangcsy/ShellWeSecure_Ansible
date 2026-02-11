#!/bin/bash

################################################################################
# KISA 취약점 분석: U-57 (Rocky 9)
# 항목명: Ftpusers 파일 설정
# 점검 내용: FTP 서비스에 root 계정 접근 제한 설정 여부 점검
# 판단 기준:
#   양호: root 계정 접속을 차단한 경우
#   취약: root 계정 접속을 허용한 경우
# 위험도: 중
#
# 개선 포인트(오판/우회 방지):
# - vsftpd:
#   1) /etc/pam.d/vsftpd 에서 pam_listfile.so 가 실제로 참조하는 차단 파일(file=...)을 파싱 후 root 포함 여부 확인
#   2) /etc/vsftpd/vsftpd.conf 에서 userlist_enable/userlist_deny/userlist_file 을 파싱하여
#      user_list가 "차단 목록"인지 "허용 목록"인지 올바르게 해석
# - proftpd:
#   1) RootLogin 설정은 "주석 제외 + 마지막 유효값" 기준으로 판정
#   2) /etc/ftpusers(또는 /etc/ftpd/ftpusers) 내 root 포함 여부 확인
#
# 출력 규칙:
# 1번째 줄: STATUS (양호|취약|수동 확인 필요|점검 불가)
# 2번째 줄: CURRENT_STATE (요약 문자열)
################################################################################

status="양호"
current_state="FTP 서비스 미사용 (N/A)"

# 내부 변수
vsftpd_installed=false
proftpd_installed=false
target_service=""

root_blocked=false
evidence=()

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
is_running() { systemctl is-active --quiet "${1}.service" 2>/dev/null; }
is_enabled() { systemctl is-enabled --quiet "${1}.service" 2>/dev/null; }

if [[ "$vsftpd_installed" == true ]] && is_running "vsftpd"; then
  target_service="vsftpd"
elif [[ "$proftpd_installed" == true ]] && is_running "proftpd"; then
  target_service="proftpd"
elif [[ "$vsftpd_installed" == true ]] && is_enabled "vsftpd"; then
  target_service="vsftpd"
elif [[ "$proftpd_installed" == true ]] && is_enabled "proftpd"; then
  target_service="proftpd"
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
# 공통 함수
# -----------------------------
strip_comments() {
  # # 주석 및 공백라인 제거
  grep -vE '^[[:space:]]*#' "$1" 2>/dev/null | sed '/^[[:space:]]*$/d'
}

file_has_root() {
  local f="$1"
  [[ -r "$f" ]] || return 2  # unreadable
  strip_comments "$f" | grep -qxw "root" && return 0 || return 1
}

# key=value 형태 파싱 (주석 제외, 공백 허용)
get_kv() {
  local key="$1"
  local file="$2"
  local line
  line="$(strip_comments "$file" | grep -iE "^[[:space:]]*${key}[[:space:]]*=" | tail -n 1 || true)"
  [[ -z "$line" ]] && return 1
  # = 이후 트림
  echo "$line" | awk -F= '{print $2}' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//'
  return 0
}

# -----------------------------
# 4. vsftpd 점검
# -----------------------------
check_vsftpd() {
  local pam_file="/etc/pam.d/vsftpd"
  local conf_file="/etc/vsftpd/vsftpd.conf"

  local blocked=false

  # 4-1) PAM pam_listfile.so 기반 차단 파일 파싱 (실제 참조 파일이 무엇인지 확인)
  if [[ -f "$pam_file" ]]; then
    if [[ ! -r "$pam_file" ]]; then
      # PAM 파일을 못 읽으면 정확 판정 불가
      evidence+=("vsftpd PAM($pam_file) 읽기권한 없음")
    else
      # pam_listfile.so 줄에서 file=... 추출 (여러 줄 있을 수 있음)
      # 예: auth required pam_listfile.so item=user sense=deny file=/etc/vsftpd/ftpusers onerr=succeed
      while IFS= read -r ln; do
        # 주석 제외
        [[ "$ln" =~ ^[[:space:]]*# ]] && continue
        echo "$ln" | grep -qi 'pam_listfile\.so' || continue

        # file= 경로 추출
        fpath="$(echo "$ln" | sed -n 's/.*file=\([^[:space:]]\+\).*/\1/p')"
        [[ -z "$fpath" ]] && continue

        # sense=deny 인 경우에만 "차단" 근거로 인정(그 외는 오판 위험)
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

  # 4-2) vsftpd user_list 기능 파싱(차단/허용 모드 정확 해석)
  if [[ -f "$conf_file" && -r "$conf_file" ]]; then
    userlist_enable="$(get_kv "userlist_enable" "$conf_file" || true)"
    userlist_deny="$(get_kv "userlist_deny" "$conf_file" || true)"
    userlist_file="$(get_kv "userlist_file" "$conf_file" || true)"

    # 기본값 가정(vsftpd 일반 관행): enable=NO면 미사용, file 지정 없으면 /etc/vsftpd/user_list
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
          # root가 리스트에 있음
          if echo "$userlist_deny" | grep -qiE '^YES$'; then
            blocked=true
            evidence+=("vsftpd userlist_deny=YES: ${userlist_file}에 root 존재(차단)")
          else
            # userlist_deny=NO => allowlist 모드: root가 있으면 허용이므로 취약 근거
            evidence+=("vsftpd userlist_deny=NO(허용목록): ${userlist_file}에 root 존재(허용 위험)")
          fi
        else
          # root가 리스트에 없음
          if echo "$userlist_deny" | grep -qiE '^NO$'; then
            # allowlist 모드에서 root가 없으면 차단된 것으로 볼 수 있음(허용목록에 없으니)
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

  # 최종: 차단 근거가 하나라도 확실하면 blocked=true
  [[ "$blocked" == true ]] && return 0 || return 1
}

# -----------------------------
# 5. proftpd 점검
# -----------------------------
check_proftpd() {
  local blocked=false

  # 5-1) ftpusers 파일 기반 차단 확인
  # (환경에 따라 다르므로 두 경로 후보 확인)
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

  # 5-2) RootLogin 설정(주석 제외 + 마지막 유효값) 확인
  # Include까지 완전 추적은 안 하지만, 최소한 본 파일에서 "마지막 유효값"을 반영
  local conf_file="/etc/proftpd.conf"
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

      # Include 사용 시 스크립트 한계 안내(오판 방지용)
      if strip_comments "$conf_file" | grep -qiE '^[[:space:]]*Include'; then
        evidence+=("proftpd: Include 사용(추가 설정 파일에 RootLogin/ftpusers 정책 존재 가능)")
      fi
    fi
  else
    evidence+=("proftpd 설정 파일 미존재: $conf_file")
  fi

  [[ "$blocked" == true ]] && return 0 || return 1
}

# -----------------------------
# 6. 서비스별 점검 실행
# -----------------------------
if [[ "$target_service" == "vsftpd" ]]; then
  if check_vsftpd; then
    root_blocked=true
  else
    root_blocked=false
  fi
elif [[ "$target_service" == "proftpd" ]]; then
  if check_proftpd; then
    root_blocked=true
  else
    root_blocked=false
  fi
fi

# -----------------------------
# 7. 결과 판정 및 출력
# -----------------------------
# evidence 배열을 한 줄 문자열로 합치기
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
