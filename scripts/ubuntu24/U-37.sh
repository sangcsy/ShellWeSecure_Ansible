#!/bin/bash

################################################################################
# KISA 취약점 분석: U-37
# 항목명: crontab 설정파일 권한 설정 미흡
# 점검 내용: crontab 및 at 관련 설정파일의 소유자 및 권한 설정 적절성 여부 점검
# 판단 기준:
#   양호: 관련 설정파일의 소유자가 root이고 권한이 적절한 경우
#   취약: 소유자가 root가 아니거나 권한이 부적절한 경우
# 위험도: 상
################################################################################

status="양호"
current_state="crontab/at 명령어 및 설정파일 권한 양호로 판단"

vuln_reasons=()

# --------------------------------------------------
# 1) 명령어 파일 점검 (750 이하)
# --------------------------------------------------
cmd_targets=(/usr/bin/crontab /usr/bin/at)

for f in "${cmd_targets[@]}"; do
  if [[ -f "$f" ]]; then
    owner=$(stat -c '%U' "$f")
    perm=$(stat -c '%a' "$f")

    # 소유자 root 확인
    if [[ "$owner" != "root" ]]; then
      vuln_reasons+=("${f} 소유자 root 아님(owner=${owner})")
    fi

    # 750 초과 여부 확인
    if (( perm > 750 )); then
      vuln_reasons+=("${f} 권한 750 초과(perm=${perm})")
    fi
  fi
done

# --------------------------------------------------
# 2) 설정 파일 점검 (root 소유, 640 이하)
# --------------------------------------------------
config_targets=(
  /etc/crontab
  /etc/cron.allow
  /etc/cron.deny
  /etc/at.allow
  /etc/at.deny
)

# /etc/cron.d 내부 파일 추가
if [[ -d /etc/cron.d ]]; then
  for f in /etc/cron.d/*; do
    [[ -f "$f" ]] && config_targets+=("$f")
  done
fi

for f in "${config_targets[@]}"; do
  if [[ -f "$f" ]]; then
    owner=$(stat -c '%U' "$f")
    perm=$(stat -c '%a' "$f")

    # 소유자 root 확인
    if [[ "$owner" != "root" ]]; then
      vuln_reasons+=("${f} 소유자 root 아님(owner=${owner})")
    fi

    # 특수권한 존재 여부
    if (( perm >= 1000 )); then
      vuln_reasons+=("${f} 특수권한 설정됨(perm=${perm})")
    fi

    # 640 초과 여부 확인
    if (( perm > 640 )); then
      vuln_reasons+=("${f} 권한 640 초과(perm=${perm})")
    fi
  fi
done

# --------------------------------------------------
# 최종 판정
# --------------------------------------------------
if (( ${#vuln_reasons[@]} > 0 )); then
  status="취약"
  current_state=$(printf "%s; " "${vuln_reasons[@]}")
fi

printf "%s\n%s\n" "$status" "$current_state"
