#!/bin/bash
################################################################################
# KISA 취약점 분석: U-40
# 항목명: NFS 접근 통제
# 점검 내용: /etc/exports 파일의 접근 통제 및 소유자/권한 설정 여부 점검
# 판단 기준:
#   양호: NFS 미사용 OR (접근통제 설정 + 파일권한 644이하 + 소유자 root)
#   취약: NFS 사용 + (접근통제 미설정 OR 파일권한 644초과 OR 소유자 root 아님)
################################################################################

status="양호"
current_state=""
exports="/etc/exports"

# --------------------------------------------------
# 1) NFS 서비스 실행 여부 확인 (완전히 재작성)
# --------------------------------------------------
nfs_running=false

# Method 1: systemctl로 서비스 상태 확인
if command -v systemctl >/dev/null 2>&1; then
  for svc in nfs-server nfs-kernel-server nfs nfsd; do
    # is-active는 active 상태만 true 반환
    if systemctl is-active "${svc}.service" >/dev/null 2>&1; then
      nfs_running=true
      break
    fi
    if systemctl is-active "${svc}" >/dev/null 2>&1; then
      nfs_running=true
      break
    fi
  done
fi

# Method 2: 프로세스 확인 (grep 자기 자신 제외)
if [[ "$nfs_running" == false ]]; then
  # nfsd 관련 프로세스 확인 (grep 자신은 제외)
  nfs_procs=$(ps -eo comm,args 2>/dev/null | grep -v grep | grep -E 'nfsd|rpc.nfsd' | wc -l)
  if (( nfs_procs > 0 )); then
    nfs_running=true
  fi
fi

# Method 3: /proc/fs/nfsd 마운트 확인 (NFS 서버가 실행되면 생성됨)
if [[ "$nfs_running" == false ]]; then
  if mount | grep -q 'nfsd on /proc/fs/nfsd'; then
    nfs_running=true
  fi
fi

# NFS 미사용이면 즉시 양호 처리 후 종료
if [[ "$nfs_running" == false ]]; then
  status="양호"
  current_state="NFS 미사용"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# --------------------------------------------------
# 여기부터는 NFS가 실행 중인 경우만 도달
# --------------------------------------------------

vuln_reasons=()

# --------------------------------------------------
# 2) /etc/exports 파일 존재 확인
# --------------------------------------------------
if [[ ! -f "$exports" ]]; then
  status="취약"
  current_state="NFS 서비스 실행 중이나 /etc/exports 파일 미존재"
  printf "%s\n%s\n" "$status" "$current_state"
  exit 0
fi

# --------------------------------------------------
# 3) 파일 소유자 확인 (root 여부)
# --------------------------------------------------
owner=$(stat -c '%U' "$exports" 2>/dev/null)
if [[ "$owner" != "root" ]]; then
  vuln_reasons+=("소유자 위반(현재:${owner}, 기준:root)")
fi

# --------------------------------------------------
# 4) 파일 권한 확인 (644 이하)
# --------------------------------------------------
perm=$(stat -c '%a' "$exports" 2>/dev/null)

if [[ -n "$perm" ]]; then
  # 각 자리수 추출
  owner_perm=$((perm / 100))
  group_perm=$(((perm / 10) % 10))
  other_perm=$((perm % 10))
  
  perm_violations=()
  
  # 비트마스크 검사
  if (( (owner_perm & ~6) != 0 )); then
    perm_violations+=("owner:${owner_perm}")
  fi
  
  if (( (group_perm & ~4) != 0 )); then
    perm_violations+=("group:${group_perm}")
  fi
  
  if (( (other_perm & ~4) != 0 )); then
    perm_violations+=("other:${other_perm}")
  fi
  
  if (( ${#perm_violations[@]} > 0 )); then
    detail=$(IFS=','; echo "${perm_violations[*]}")
    vuln_reasons+=("권한 과다(현재:${perm}, 기준:644 이하, 위반:${detail})")
  fi
fi

# --------------------------------------------------
# 5) 접근 통제 설정 확인
# --------------------------------------------------
config_lines=$(grep -Ev '^[[:space:]]*($|#)' "$exports" 2>/dev/null)

if [[ -z "$config_lines" ]]; then
  vuln_reasons+=("접근 통제 설정 없음")
else
  weak_configs=()
  
  while IFS= read -r line; do
    share_path=$(echo "$line" | awk '{print $1}')
    hosts_part=$(echo "$line" | cut -d' ' -f2-)
    
    # 모든 호스트 허용 패턴
    if echo "$hosts_part" | grep -qE '^\*[[:space:]]|^\*\(|^0\.0\.0\.0/0'; then
      weak_configs+=("${share_path}:모든호스트허용")
    fi
    
    # rw + no_root_squash 조합
    if echo "$hosts_part" | grep -qE '\brw\b' && \
       echo "$hosts_part" | grep -qE '\bno_root_squash\b'; then
      weak_configs+=("${share_path}:rw+no_root_squash")
    fi
  done <<< "$config_lines"
  
  if (( ${#weak_configs[@]} > 0 )); then
    detail=$(IFS=';'; echo "${weak_configs[*]}")
    vuln_reasons+=("취약한 접근통제(${detail})")
  fi
fi

# --------------------------------------------------
# 6) 최종 판정 출력
# --------------------------------------------------
if (( ${#vuln_reasons[@]} > 0 )); then
  status="취약"
  current_state=$(IFS='; '; echo "${vuln_reasons[*]}")
else
  status="양호"
  current_state="NFS 접근 통제 설정 적절"
fi

printf "%s\n%s\n" "$status" "$current_state"