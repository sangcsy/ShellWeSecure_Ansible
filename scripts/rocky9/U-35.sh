#!/bin/bash

####################################################################
# KISA 취약점 분석: U-35
# 항목명: 공유 서비스에 대한 익명 접근 제한
# 점검 내용: FTP/NFS/Samba 등 공유 서비스의 익명 접근 허용 여부 점검
# 판단 기준:
#   양호: 공유 서비스에 대해 익명 접근이 제한되어 있거나 공유 서비스를 사용하지 않는 경우
#   취약: 공유 서비스에 대해 익명 접근이 허용된 경우
# 위험도: 상
####################################################################

status="양호"
current_state="공유 서비스 미사용 또는 익명 접근 제한으로 판단"

service_used=false
vuln_reasons=()
manual_reasons=()

# ----------------------------------------
# 0) 기본 FTP 계정
# ----------------------------------------
if [[ -r /etc/passwd ]]; then
  found_users="$(awk -F: '($1=="ftp" || $1=="anonymous") && $7 !~ /(nologin|false)/ {print $1}' /etc/passwd | paste -sd, -)"

  if [[ -n "$found_users" ]]; then
    service_used=true
    vuln_reasons+=("로그인 가능한 FTP 익명 계정 존재: /etc/passwd(${found_users})")
  fi
else
  manual_reasons+=("/etc/passwd 읽기 불가")
fi

# ----------------------------------------
# 1) vsftpd
# ----------------------------------------
vsftpd_confs=(/etc/vsftpd.conf /etc/vsftpd/vsftpd.conf)

for c in "${vsftpd_confs[@]}"; do
  if [[ -f "$c" ]]; then
    service_used=true

    if grep -Eiv '^[[:space:]]*#' "$c" | \
       grep -Eiq '^[[:space:]]*anonymous_enable[[:space:]]*=[[:space:]]*(YES|yes)'; then
      vuln_reasons+=("vsftpd 익명 접근 허용: ${c}(anonymous_enable=YES)")
    fi
  fi
done

# ----------------------------------------
# 2) proftpd
# ----------------------------------------
proftpd_confs=(/etc/proftpd.conf /etc/proftpd/proftpd.conf /etc/proftpd/proftpd.conf.default)

for c in "${proftpd_confs[@]}"; do
  if [[ -f "$c" ]]; then
    service_used=true

    if grep -Eiv '^[[:space:]]*#' "$c" | \
       grep -Eiq '<Anonymous'; then
      vuln_reasons+=("proftpd 익명 접근 허용 추정: ${c}")
    fi
  fi
done

# ----------------------------------------
# 3) NFS (★ 보강)
# ----------------------------------------
if [[ -f /etc/exports ]]; then
  service_used=true

  # 전체 공개 export 탐지
  if grep -Eiq '^[^#].*\*[[:space:]]*\(' /etc/exports; then
    vuln_reasons+=("NFS 전체 공개 export 설정 존재: /etc/exports")
  fi

  # root 권한 제한 해제
  if grep -Eiq 'no_root_squash' /etc/exports; then
    vuln_reasons+=("NFS no_root_squash 설정 존재: /etc/exports")
  fi

  # 기존 anon 옵션 탐지 유지
  if grep -Eiq '(anonuid|anongid|anon[[:space:]]*=)' /etc/exports; then
    if ! grep -Eiq 'anon[[:space:]]*=[[:space:]]*-1' /etc/exports; then
      vuln_reasons+=("NFS anon 관련 옵션 존재: /etc/exports")
    fi
  fi
fi

# ----------------------------------------
# 4) Samba (★ 보강)
# ----------------------------------------
samba_confs=(/etc/samba/smb.conf)

for c in "${samba_confs[@]}"; do
  if [[ -f "$c" ]]; then
    service_used=true

    if grep -Eiv '^[[:space:]]*#' "$c" | \
       grep -Eiq 'guest[[:space:]]+ok[[:space:]]*=[[:space:]]*(yes|YES)'; then
      vuln_reasons+=("Samba guest ok=yes 설정 존재: ${c}")
    fi

    # 추가 보강
    if grep -Eiv '^[[:space:]]*#' "$c" | \
       grep -Eiq 'map[[:space:]]+to[[:space:]]+guest[[:space:]]*=[[:space:]]*Bad User'; then
      vuln_reasons+=("Samba map to guest=Bad User 설정 존재: ${c}")
    fi
  fi
done

# ----------------------------------------
# 최종 판정
# ----------------------------------------
if (( ${#vuln_reasons[@]} > 0 )); then
  status="취약"
  current_state="$(printf "%s; " "${vuln_reasons[@]}")"
  current_state="${current_state%; }"

elif (( ${#manual_reasons[@]} > 0 )); then
  status="수동 확인 필요"
  current_state="$(printf "%s; " "${manual_reasons[@]}")"
  current_state="${current_state%; }"

elif [[ "$service_used" == false ]]; then
  status="양호"
  current_state="공유 서비스 미사용"

else
  status="양호"
  current_state="공유 서비스 사용 중이나 익명 접근 미허용"
fi

printf "%s\n%s\n" "$status" "$current_state"
