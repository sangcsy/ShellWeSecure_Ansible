#!/bin/bash

####################################################################
# KISA 취약점 분석: U-35
# 항목명: 공유 서비스에 대한 익명 접근 제한
# 대상 OS: Rocky Linux 9
# 판단 기준:
#   양호: 공유 서비스에 대해 익명 접근을 제한한 경우
#   취약: 공유 서비스에 대해 익명 접근을 허용한 경우
# 위험도: 상
####################################################################

status="양호"
current_state="공유 서비스 미사용 또는 익명 접근 제한"

service_used=false
vuln_reasons=()
manual_reasons=()

check_service_active() {
    systemctl is-active "$1" &>/dev/null
}

# --------------------------------------------------
# 1. vsftpd 점검
# --------------------------------------------------

if rpm -q vsftpd &>/dev/null; then
    service_used=true

    if check_service_active vsftpd; then
        vsftpd_confs=(/etc/vsftpd.conf /etc/vsftpd/vsftpd.conf)

        for c in "${vsftpd_confs[@]}"; do
            [[ -f "$c" ]] || continue

            if grep -Eiv '^[[:space:]]*#' "$c" | \
               grep -Eiq '^[[:space:]]*anonymous_enable[[:space:]]*=[[:space:]]*(YES|yes)'; then
                vuln_reasons+=("vsftpd 익명 접근 허용 (${c})")
            fi
        done
    fi
fi

# --------------------------------------------------
# 2. ProFTPD 점검 (EPEL 설치 환경 대응)
# --------------------------------------------------

if rpm -q proftpd &>/dev/null; then
    service_used=true

    if check_service_active proftpd; then
        for c in /etc/proftpd*.conf /etc/proftpd/conf.d/*.conf; do
            [[ -f "$c" ]] || continue

            if grep -Eiv '^[[:space:]]*#' "$c" | \
               grep -Eiq '<Anonymous'; then
                vuln_reasons+=("proftpd 익명 접근 허용 (${c})")
            fi
        done
    fi
fi

# --------------------------------------------------
# 3. NFS 점검
# --------------------------------------------------

if rpm -q nfs-utils &>/dev/null; then
    service_used=true

    if check_service_active nfs-server && [[ -f /etc/exports ]]; then

        # 전체 공개 export 탐지
        if grep -Eiq '^[^#].*\*[[:space:]]*\(' /etc/exports; then
            vuln_reasons+=("NFS 전체 공개 export 설정 존재 (/etc/exports)")
        fi

        # root 권한 제한 해제 탐지
        if grep -Eiq 'no_root_squash' /etc/exports; then
            vuln_reasons+=("NFS no_root_squash 설정 존재 (/etc/exports)")
        fi
    fi
fi

# --------------------------------------------------
# 4. Samba 점검
# --------------------------------------------------

if rpm -q samba &>/dev/null; then
    service_used=true

    if check_service_active smb && [[ -f /etc/samba/smb.conf ]]; then

        if grep -Eiv '^[[:space:]]*#' /etc/samba/smb.conf | \
           grep -Eiq 'guest[[:space:]]+ok[[:space:]]*=[[:space:]]*yes'; then
            vuln_reasons+=("Samba guest ok=yes 설정 존재")
        fi

        if grep -Eiv '^[[:space:]]*#' /etc/samba/smb.conf | \
           grep -Eiq 'map[[:space:]]+to[[:space:]]+guest[[:space:]]*=[[:space:]]*Bad User'; then
            vuln_reasons+=("Samba map to guest=Bad User 설정 존재")
        fi
    fi
fi

# --------------------------------------------------
# 5. 기본 ftp/anonymous 계정 존재 여부
# --------------------------------------------------

if [[ -r /etc/passwd ]]; then
    if awk -F: '$1=="ftp" || $1=="anonymous"' /etc/passwd | \
       grep -vqE '/sbin/nologin|/bin/false'; then
        vuln_reasons+=("로그인 가능한 ftp/anonymous 계정 존재")
    fi
fi

# --------------------------------------------------
# 최종 판정
# --------------------------------------------------

if (( ${#vuln_reasons[@]} > 0 )); then
    status="취약"
    current_state=$(printf "%s; " "${vuln_reasons[@]}")
    current_state="${current_state%; }"

elif [[ "$service_used" == false ]]; then
    status="양호"
    current_state="공유 서비스 미사용"

else
    status="양호"
    current_state="공유 서비스 사용 중이나 익명 접근 설정 미검출"
fi

printf "%s\n%s\n" "$status" "$current_state"
