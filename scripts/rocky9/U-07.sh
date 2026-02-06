#!/bin/bash

###############################################################################
# U-07: 불필요한 계정 제거
###############################################################################

SYSTEM_ACCOUNTS=(
    "root" "bin" "daemon" "adm" "lp" "sync" "shutdown" "halt" "mail"
    "operator" "games" "ftp" "nobody" "systemd-network" "dbus" "polkitd"
    "sshd" "postfix" "chrony" "systemd-resolve" "systemd-timesync"
    "tss" "cockpit-ws" "cockpit-wsinstance"
)

VALID_USERS=(
    "admin"
    "operator"
)

INACTIVE_DAYS=90
INACTIVE_SECONDS=$((INACTIVE_DAYS * 86400))

check_unnecessary_accounts() {
    local unnecessary_accounts=()
    local now
    now=$(date +%s)

    while IFS=: read -r username _ uid _ _ _ _; do
        # 일반 사용자만
        if [ "$uid" -lt 1000 ] || [ "$uid" -ge 65534 ]; then
            continue
        fi

        # 시스템/정상 계정 제외
        [[ " ${SYSTEM_ACCOUNTS[*]} " =~ " ${username} " ]] && continue
        [[ " ${VALID_USERS[*]} " =~ " ${username} " ]] && continue

        lastlog_output=$(lastlog -u "$username" 2>/dev/null | tail -n 1)

        if echo "$lastlog_output" | grep -qi "Never logged in"; then
            unnecessary_accounts+=("$username (로그인 기록 없음)")
            continue
        fi

        last_login_date=$(echo "$lastlog_output" | awk '{for (i=4; i<=NF; i++) printf $i " "}')

        last_login_ts=$(date -d "$last_login_date" +%s 2>/dev/null)

        if [ -z "$last_login_ts" ]; then
            unnecessary_accounts+=("$username (로그인 일시 파악 불가)")
            continue
        fi

        inactive_seconds=$((now - last_login_ts))

        if [ "$inactive_seconds" -gt "$INACTIVE_SECONDS" ]; then
            inactive_days=$((inactive_seconds / 86400))
            unnecessary_accounts+=("$username (${inactive_days}일 미접속)")
        fi
    done < /etc/passwd

    if [ "${#unnecessary_accounts[@]}" -eq 0 ]; then
        printf "%s\n" "양호"
        printf "%s\n" "불필요한 계정이 존재하지 않음"
    else
        printf "%s\n" "취약"
        printf "%s\n" "불필요한 계정 ${#unnecessary_accounts[@]}개 발견: ${unnecessary_accounts[*]}"
    fi
}

# 사전 점검
if [ ! -f /etc/passwd ]; then
    printf "%s\n" "점검 불가"
    printf "%s\n" "/etc/passwd 파일이 존재하지 않음"
    exit 0
fi

if ! command -v lastlog >/dev/null 2>&1; then
    printf "%s\n" "점검 불가"
    printf "%s\n" "lastlog 명령어를 찾을 수 없음"
    exit 0
fi

check_unnecessary_accounts
exit 0
