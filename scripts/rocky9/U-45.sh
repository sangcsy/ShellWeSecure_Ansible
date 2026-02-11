#!/bin/bash

################################################################################
# KISA 취약점 분석: U-45 (Rocky Linux 9 기준)
# 항목명: 메일 서비스 버전 점검
# 점검 내용: 취약한 버전의 메일 서비스 이용 여부 점검
# 판단 기준:
#   양호: 메일 서비스 버전이 최신 버전(업데이트 필요 없음)인 경우
#   취약: 메일 서비스 버전이 최신 버전이 아닌 경우(업데이트 필요)
# 위험도: 상 
################################################################################

status="양호"
current_state="메일 서비스 미설치/업데이트 필요 없음으로 판단"

found_any=false
need_update=false
unknown_latest=false

details=()
rc=""

# Rocky9 패키지 기준(대표 MTA)
pkgs=(postfix sendmail exim)

# --------------------------------------------------
# 유틸: 패키지 설치 여부
# --------------------------------------------------
is_installed() {
  local p="$1"
  rpm -q "$p" >/dev/null 2>&1
}

# --------------------------------------------------
# 유틸: 설치 버전(EVR) 조회
# --------------------------------------------------
get_evr() {
  local p="$1"
  rpm -q --qf '%{NAME}-%{EPOCH}:%{VERSION}-%{RELEASE}' "$p" 2>/dev/null \
    | sed -E 's/-\(none\):/-0:/'
}

# --------------------------------------------------
# 유틸: 서비스 active 여부(참고 정보)
# --------------------------------------------------
is_active() {
  local p="$1"
  if command -v systemctl >/dev/null 2>&1; then
    if systemctl is-active --quiet "${p}.service" 2>/dev/null; then
      return 0
    fi
  fi
  case "$p" in
    postfix) pgrep -f 'postfix/(master|pickup|qmgr)' >/dev/null 2>&1 ;;
    sendmail) pgrep -x sendmail >/dev/null 2>&1 ;;
    exim) pgrep -x exim >/dev/null 2>&1 ;;
    *) return 1 ;;
  esac
}

# --------------------------------------------------
# 유틸: "최신 여부" 판단 (Rocky9: dnf/yum 기준)
# - check-update <pkg>:
#     exit 0  : 업데이트 없음
#     exit 100: 업데이트 있음
#     기타    : 판단 불가
# --------------------------------------------------
check_update_available() {
  local p="$1"
  local rc

  if command -v dnf >/dev/null 2>&1; then
    dnf -q check-update "$p" >/dev/null 2>&1
    rc=$?
    if [[ $rc -eq 100 ]]; then
      return 0   # update available
    elif [[ $rc -eq 0 ]]; then
      return 1   # no update
    else
      return 2   # unknown
    fi

  elif command -v yum >/dev/null 2>&1; then
    yum -q check-update "$p" >/dev/null 2>&1
    rc=$?
    if [[ $rc -eq 100 ]]; then
      return 0
    elif [[ $rc -eq 0 ]]; then
      return 1
    else
      return 2
    fi

  else
    return 2
  fi
}

# --------------------------------------------------
# 메인 점검
# --------------------------------------------------
if ! command -v rpm >/dev/null 2>&1; then
  status="점검 불가"
  current_state="rpm 명령 미존재로 패키지/버전 점검 불가"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

for p in "${pkgs[@]}"; do
  if is_installed "$p"; then
    found_any=true

    evr="$(get_evr "$p")"
    run="inactive"
    if is_active "$p"; then run="active"; fi

    upd_state="unknown"
    if check_update_available "$p"; then
      upd_state="update-available"
      need_update=true
    else
      rc=$?
      if [[ $rc -eq 1 ]]; then
        upd_state="no-update"
      else
        upd_state="unknown"
        unknown_latest=true
      fi
    fi

    details+=("${p}(${run}, ${upd_state}, ${evr})")
  fi
done

# --------------------------------------------------
# 최종 판정
# --------------------------------------------------
if [[ "$found_any" == false ]]; then
  status="양호"
  current_state="메일 서비스 미설치(rpm 기준: postfix/sendmail/exim 미검출)"

elif [[ "$need_update" == true ]]; then
  status="취약"
  current_state="메일 서비스 최신 아님(업데이트 필요): $(printf "%s; " "${details[@]}")"
  current_state="${current_state%; }"

elif [[ "$unknown_latest" == true ]]; then
  status="수동 확인 필요"
  current_state="메일 서비스 설치됨(최신 여부 자동판단 불가: repo/dnf 상태 확인 필요): $(printf "%s; " "${details[@]}")"
  current_state="${current_state%; }"

else
  status="양호"
  current_state="메일 서비스 최신(업데이트 필요 없음): $(printf "%s; " "${details[@]}")"
  current_state="${current_state%; }"
fi

printf "%s\n%s\n" "$status" "$current_state"
