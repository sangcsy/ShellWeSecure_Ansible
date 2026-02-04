#!/bin/bash

################################################################################
# KISA 주요정보통신기반시설 기술적 취약점 분석·평가 가이드
# Unix 서버 취약점 자동 점검 스크립트 - 공통 함수
# 대상: Rocky Linux 9/10, Ubuntu 24.04 LTS
################################################################################

set -euo pipefail

# 색상 정의
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

################################################################################
# 기본 검증 함수
################################################################################

# JSON 출력 함수
output_json() {
    local code="$1"
    local status="$2"
    local current_state="$3"
    
    printf '%s\n' "{\"code\":\"${code}\",\"status\":\"${status}\",\"currentState\":\"${current_state}\"}"
}

# 루트 권한 확인
check_root() {
    if [[ $EUID -ne 0 ]]; then
        echo "Error: This script must be run as root" >&2
        exit 1
    fi
}

# OS 타입 판단 (rocky 또는 ubuntu)
get_os_type() {
    if grep -qi "rocky" /etc/os-release 2>/dev/null; then
        echo "rocky"
    elif grep -qi "ubuntu" /etc/os-release 2>/dev/null; then
        echo "ubuntu"
    else
        echo "unknown"
    fi
}

# 명령어 존재 여부 확인
command_exists() {
    command -v "$1" >/dev/null 2>&1
}

################################################################################
# 취약점 평가 함수
################################################################################

# 상태 판단 함수
# 양호(Good), 취약(Vulnerable), 수동확인필요(Manual)
evaluate_status() {
    local result="$1"  # 검사 결과 (true=양호, false=취약, skip=수동확인필요)
    
    case "$result" in
        true)
            echo "양호"
            ;;
        false)
            echo "취약"
            ;;
        skip)
            echo "수동 확인 필요"
            ;;
        *)
            echo "수동 확인 필요"
            ;;
    esac
}

################################################################################
# 설정 파일 분석 함수
################################################################################

# sshd_config 설정 확인
check_sshd_config() {
    local key="$1"
    local expected="$2"
    
    if [[ ! -f /etc/ssh/sshd_config ]]; then
        return 1
    fi
    
    # 주석 제거 및 값 추출
    local value=$(grep -E "^[[:space:]]*${key}" /etc/ssh/sshd_config 2>/dev/null | \
                 grep -v "^[[:space:]]*#" | \
                 awk '{print $NF}' | tail -1 | tr '[:lower:]' '[:upper:]')
    
    if [[ "$value" == "$expected" ]]; then
        return 0
    fi
    return 1
}

# 시스템 파일 권한 확인
check_file_permission() {
    local file="$1"
    local expected_perm="$2"
    
    if [[ ! -e "$file" ]]; then
        return 1
    fi
    
    local current_perm=$(stat -c '%a' "$file" 2>/dev/null || stat -f '%A' "$file" 2>/dev/null)
    
    if [[ "$current_perm" == "$expected_perm" ]]; then
        return 0
    fi
    return 1
}

# PAM 설정 확인
check_pam_config() {
    local module="$1"
    
    local pam_file=""
    if [[ -f /etc/pam.d/system-auth ]]; then
        pam_file=/etc/pam.d/system-auth
    elif [[ -f /etc/pam.d/common-password ]]; then
        pam_file=/etc/pam.d/common-password
    fi
    
    if [[ -z "$pam_file" ]]; then
        return 1
    fi
    
    if grep -q "$module" "$pam_file" 2>/dev/null; then
        return 0
    fi
    return 1
}

# 서비스 활성화 상태 확인
check_service_status() {
    local service="$1"
    local expected_status="${2:-inactive}"  # inactive 또는 active
    
    local status=$(systemctl is-active "$service" 2>/dev/null || echo "inactive")
    
    if [[ "$status" == "$expected_status" ]]; then
        return 0
    fi
    return 1
}

# 커널 파라미터 확인
check_kernel_param() {
    local param="$1"
    local expected="$2"
    
    local current=$(sysctl -n "$param" 2>/dev/null || echo "")
    
    if [[ "$current" == "$expected" ]]; then
        return 0
    fi
    return 1
}

################################################################################
# 정보 수집 함수
################################################################################

# SSHD 특정 설정 값 추출
get_sshd_value() {
    local key="$1"
    
    if [[ ! -f /etc/ssh/sshd_config ]]; then
        echo "설정 파일 없음"
        return 1
    fi
    
    local value=$(grep -E "^[[:space:]]*${key}" /etc/ssh/sshd_config 2>/dev/null | \
                 grep -v "^[[:space:]]*#" | \
                 awk '{$1=""; print $0}' | sed 's/^[[:space:]]*//' | tail -1)
    
    if [[ -z "$value" ]]; then
        echo "기본값 또는 미설정"
    else
        echo "$value"
    fi
}

# 파일 권한 추출
get_file_permission() {
    local file="$1"
    
    if [[ ! -e "$file" ]]; then
        echo "파일 없음"
        return 1
    fi
    
    stat -c '%a' "$file" 2>/dev/null || stat -f '%A' "$file" 2>/dev/null || echo "확인 불가"
}

# 패스워드 정책 조회
get_password_policy() {
    local policy_type="${1:-max}"  # max, min, warn, lock
    local value=""
    
    case "$policy_type" in
        max)
            value=$(grep "^PASS_MAX_DAYS" /etc/login.defs 2>/dev/null | awk '{print $2}' || echo "미설정")
            ;;
        min)
            value=$(grep "^PASS_MIN_DAYS" /etc/login.defs 2>/dev/null | awk '{print $2}' || echo "미설정")
            ;;
        warn)
            value=$(grep "^PASS_WARN_AGE" /etc/login.defs 2>/dev/null | awk '{print $2}' || echo "미설정")
            ;;
        minlen)
            value=$(grep "^PASS_MIN_LEN" /etc/login.defs 2>/dev/null | awk '{print $2}' || echo "미설정")
            ;;
    esac
    
    echo "$value"
}

# 감사 설정 확인
get_auditd_status() {
    if command_exists auditctl; then
        systemctl is-active auditd 2>/dev/null || echo "inactive"
    else
        echo "auditd 미설치"
    fi
}

# 로그 파일 권한 확인
get_log_permission() {
    local log_file="$1"
    
    if [[ ! -e "$log_file" ]]; then
        echo "파일 없음"
        return 1
    fi
    
    stat -c '%a %U:%G' "$log_file" 2>/dev/null || stat -f '%A' "$log_file" 2>/dev/null || echo "확인 불가"
}

################################################################################
# 문자열 이스케이프 함수 (JSON 안전성)
################################################################################

escape_json_string() {
    local string="$1"
    
    # JSON에서 특수문자 이스케이프
    string="${string//\\/\\\\}"     # 백슬래시
    string="${string//\"/\\\"}"     # 큰따옴표
    string="${string//$'\n'/\\n}"   # 개행
    string="${string//$'\r'/\\r}"   # 캐리지 리턴
    string="${string//$'\t'/\\t}"   # 탭
    
    echo "$string"
}

################################################################################
# 로그 함수
################################################################################

log_info() {
    echo "[INFO] $*" >&2
}

log_error() {
    echo "[ERROR] $*" >&2
}

log_debug() {
    if [[ "${DEBUG:-0}" == "1" ]]; then
        echo "[DEBUG] $*" >&2
    fi
}