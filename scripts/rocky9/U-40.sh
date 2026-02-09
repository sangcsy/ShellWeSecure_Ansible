#!/bin/bash

################################################################################
# KISA 취약점 분석: U-40
# 항목명: NFS 접근 통제
# 점검 내용: /etc/exports 파일의 접근 통제 및 소유자/권한 설정 여부 점검
# 판단 기준:
#   양호: NFS 접근 통제가 설정되어 있고 /etc/exports 소유자/권한이 적절한 경우
#   취약: 접근 통제가 없거나 소유자/권한이 부적절한 경우
################################################################################

status="양호"
current_state="NFS 접근 통제 설정 양호로 판단"

exports="/etc/exports"
vuln_reasons=()

# --------------------------------------------------
# 1) NFS 서비스 사용 여부 확인
# --------------------------------------------------
if command -v systemctl >/dev/null 2>&1; then
  if ! systemctl is-active --quiet nfs-server.service 2>/dev/null; then
    status="양호"
    current_state="NFS 미사용(nfs-server 비활성)"
    printf "%s\n%s\n" "$status" "$current_state"
    exit 0
  fi
else
  if ! ps -ef 2>/dev/null | grep -E '[n]fsd' >/dev/null; then
    status="양호"
    current_state="NFS 미사용(nfsd 프로세스 없음)"
    printf "%s\n%s\n" "$status" "$current_state"
    exit 0
  fi
fi

# --------------------------------------------------
# 2) /etc/exports 파일 존재 여부
# --------------------------------------------------
if [[ ! -f "$exports" ]]; then
  vuln_reasons+=("/etc/exports 파일 미존재")
else
  owner="$(stat -c '%U' "$exports" 2>/dev/null)"
  perm="$(stat -c '%a' "$exports" 2>/dev/null)"

  # 소유자 root
  if [[ "$owner" != "root" ]]; then
    vuln_reasons+=("/etc/exports 소유자 위반(owner=${owner})")
  fi

  # 권한 과다 여부(other 쓰기/읽기 금지 기준)
  if (( perm % 10 != 0 )); then
    vuln_reasons+=("/etc/exports other 권한 설정됨(perm=${perm})")
  fi

  # ------------------------------------------------
  # 3) 접근 통제 설정 여부
  # ------------------------------------------------
  if ! grep -Ev '^[[:space:]]*($|#)' "$exports" 2>/dev/null | grep -q .; then
    vuln_reasons+=("/etc/exports 접근 통제 설정 없음")
  fi
fi

# --------------------------------------------------
# 4) 최종 판정
# --------------------------------------------------
if (( ${#vuln_reasons[@]} > 0 )); then
  status="취약"
  current_state="$(printf "%s; " "${vuln_reasons[@]}")"
  current_state="${current_state%; }"
fi

printf "%s\n%s\n" "$status" "$current_state"