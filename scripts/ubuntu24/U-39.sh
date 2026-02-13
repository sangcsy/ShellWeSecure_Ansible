#!/bin/bash

################################################################################
# KISA 취약점 분석: U-39
# 항목명: 불필요한 NFS 서비스 비활성화
# 점검 내용: NFS 서비스 활성화 여부 점검
# 판단 기준:
#   양호: NFS 서비스가 비활성화된 경우
#   취약: NFS 서비스가 활성화된 경우
# 위험도: 상
################################################################################

status="양호"
current_state="NFS 서비스 비활성화 상태"

vuln_reasons=()

# --------------------------------------------------
# 1) systemd 서비스 점검
# --------------------------------------------------
if command -v systemctl >/dev/null 2>&1; then

  nfs_units=(
    nfs-server.service
    nfs-mountd.service
    rpcbind.service
    rpc-statd.service
  )

  for unit in "${nfs_units[@]}"; do
    if systemctl is-active --quiet "$unit" 2>/dev/null; then
      vuln_reasons+=("${unit} active")
    fi

    if systemctl is-enabled --quiet "$unit" 2>/dev/null; then
      vuln_reasons+=("${unit} enabled")
    fi
  done
fi

# --------------------------------------------------
# 2) 포트 리스닝 점검 (핵심)
# --------------------------------------------------
if command -v ss >/dev/null 2>&1; then
  for p in 111 2049; do
    if ss -lntup 2>/dev/null | grep -Eq ":${p}\b"; then
      vuln_reasons+=("포트 ${p} 리스닝 중 (NFS 관련 서비스)")
    fi
  done
fi

# --------------------------------------------------
# 3) 프로세스 기반 보조 점검
# --------------------------------------------------
if ps -ef 2>/dev/null | grep -E '[n]fsd|[r]pcbind' >/dev/null; then
  vuln_reasons+=("nfsd 또는 rpcbind 프로세스 실행 중")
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
