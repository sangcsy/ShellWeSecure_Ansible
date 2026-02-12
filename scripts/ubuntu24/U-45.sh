#!/bin/bash

################################################################################
# KISA 취약점 분석: U-45 (Ubuntu 24 전용)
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

# --------------------------------------------------
# Ubuntu 24: 필수 명령 확인
# --------------------------------------------------
if ! command -v dpkg-query >/dev/null 2>&1 || ! command -v apt-cache >/dev/null 2>&1; then
  status="점검 불가"
  current_state="dpkg-query 또는 apt-cache 명령 미존재로 패키지/버전 점검 불가"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# --------------------------------------------------
# 키 -> 후보 패키지 목록 (Ubuntu 패키지명 기준)
# --------------------------------------------------
declare -A CANDIDATES
CANDIDATES[postfix]="postfix"
CANDIDATES[sendmail]="sendmail-bin sendmail"
CANDIDATES[exim]="exim4 exim4-daemon-light exim4-daemon-heavy"

# --------------------------------------------------
# 유틸: 설치 여부
# --------------------------------------------------
is_installed() {
  local p="$1"
  dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q "install ok installed"
}

# --------------------------------------------------
# 유틸: 설치 버전 조회
# --------------------------------------------------
get_ver() {
  local p="$1"
  dpkg-query -W -f='${Version}' "$p" 2>/dev/null
}

# --------------------------------------------------
# 유틸: 서비스 active 여부(참고 정보)
# --------------------------------------------------
is_active() {
  local key="$1"
  local svc="$key"
  case "$key" in
    exim) svc="exim4" ;;
    sendmail) svc="sendmail" ;;
    postfix) svc="postfix" ;;
  esac

  if command -v systemctl >/dev/null 2>&1; then
    systemctl is-active --quiet "${svc}.service" 2>/dev/null && return 0
  fi

  case "$key" in
    postfix) pgrep -f 'postfix/(master|pickup|qmgr)' >/dev/null 2>&1 ;;
    sendmail) pgrep -x sendmail >/dev/null 2>&1 ;;
    exim) pgrep -x exim >/dev/null 2>&1 || pgrep -x exim4 >/dev/null 2>&1 ;;
    *) return 1 ;;
  esac
}

# --------------------------------------------------
# 유틸: 업데이트 필요 여부 판단(apt-cache policy)
# 반환:
#   0: update available
#   1: no update
#   2: unknown
# --------------------------------------------------
check_update_available() {
  local p="$1"
  local installed candidate

  # apt-cache policy 출력에서 Installed/Candidate 추출
  installed="$(apt-cache policy "$p" 2>/dev/null | awk -F': ' '/Installed:/{print $2; exit}')"
  candidate="$(apt-cache policy "$p" 2>/dev/null | awk -F': ' '/Candidate:/{print $2; exit}')"

  # 설치 안된 경우/값 없음은 unknown 처리(호출 측에서 이미 설치 확인했지만 방어)
  if [[ -z "$installed" || -z "$candidate" || "$installed" == "(none)" || "$candidate" == "(none)" ]]; then
    return 2
  fi

  # 설치버전과 후보버전 비교
  if dpkg --compare-versions "$candidate" gt "$installed"; then
    return 0
  elif dpkg --compare-versions "$candidate" eq "$installed"; then
    return 1
  else
    # candidate가 installed보다 낮은 비정상 케이스(핀/백포트/다운그레이드 등)
    return 2
  fi
}

# --------------------------------------------------
# 메인 점검: 키(postfix/sendmail/exim)별로 "설치된 실제 패키지"를 하나라도 찾으면 그걸 기준으로 판단
# --------------------------------------------------
for key in postfix sendmail exim; do
  installed_pkg=""

  for p in ${CANDIDATES[$key]}; do
    if is_installed "$p"; then
      installed_pkg="$p"
      break
    fi
  done

  if [[ -n "$installed_pkg" ]]; then
    found_any=true

    ver="$(get_ver "$installed_pkg")"
    run="inactive"
    if is_active "$key"; then run="active"; fi

    upd_state="unknown"
    if check_update_available "$installed_pkg"; then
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

    details+=("${key}/${installed_pkg}(${run}, ${upd_state}, ${installed_pkg}-${ver})")
  fi
done

# --------------------------------------------------
# 최종 판정
# --------------------------------------------------
if [[ "$found_any" == false ]]; then
  status="양호"
  current_state="메일 서비스 미설치(postfix/sendmail/exim 미검출)"

elif [[ "$need_update" == true ]]; then
  status="취약"
  current_state="메일 서비스 최신 아님(업데이트 필요): $(printf "%s; " "${details[@]}")"
  current_state="${current_state%; }"

elif [[ "$unknown_latest" == true ]]; then
  status="수동 확인 필요"
  current_state="메일 서비스 설치됨(최신 여부 자동판단 불가: apt repo/핀/캐시 상태 확인 필요): $(printf "%s; " "${details[@]}")"
  current_state="${current_state%; }"

else
  status="양호"
  current_state="메일 서비스 최신(업데이트 필요 없음): $(printf "%s; " "${details[@]}")"
  current_state="${current_state%; }"
fi

printf "%s\n%s\n" "$status" "$current_state"
