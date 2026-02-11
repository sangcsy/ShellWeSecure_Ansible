#!/bin/bash

################################################################################
# KISA 취약점 분석: U-33
# 항목명: 숨겨진 파일 및 디렉토리 검색 및 제거
# 점검 내용: 숨겨진 파일/디렉토리 내 의심 항목 존재 여부 점검
# 판단 기준(가이드 해석 + 실습/운영 타협):
#   양호: 의심스러운 숨김 파일/디렉토리가 발견되지 않는 경우
#   취약: 의심스러운 숨김 파일/디렉토리가 발견된 경우(제거 필요)
#   수동 확인 필요: 홈 디렉토리에서 기본 목록(화이트리스트) 외 숨김 항목이 발견된 경우
# 위험도: 하
################################################################################

status="양호"
current_state="의심스러운 숨김 파일/디렉토리가 발견되지 않았습니다."

UID_MIN=1000

# 홈 디렉토리에서 흔히 존재하는 정상 숨김 항목들(환경에 맞게 조정)
WHITELIST_REGEX='^(\.bashrc|\.bash_profile|\.profile|\.bash_logout|\.ssh|\.vimrc|\.config|\.cache|\.local|\.dbus|\.gnupg|\.mozilla|\.ansible|\.pki|\.gitconfig|\.vim|\.wget-hsts)$'

# 의심 패턴(자동으로 "취약" 근거로 삼을 최소 범위)
# - .tmp/.bak/.swp/.old 등 흔한 은닉/임시/백업 흔적
# - 숨김 실행 스크립트/바이너리 느낌(.xxx.sh/.bin 등)
# - 점이 여러 개로 시작(...), 공백 포함(".  "류), 제어문자류
SUSPICIOUS_REGEX='^(\..*(tmp|temp|bak|backup|old|swp|swo|save|dump|log|out)(\..*)?$|^\..*\.(sh|py|pl|rb|bin|exe)$|^\.\.+|.*[[:space:]].*)$'

# 전역 임시 경로(선택 확장)
CHECK_DIRS=("/tmp" "/var/tmp" "/dev/shm")

suspicious_items=()  # 취약 근거
review_items=()      # 홈에서 화이트리스트 밖 → 수동 확인

# 1) 사용자 홈 디렉토리 점검
while IFS=: read -r user _ uid _ _ home shell; do
  [[ "$shell" =~ (false|nologin)$ ]] && continue
  [[ "$uid" -lt "$UID_MIN" ]] && continue
  [[ -z "$home" || "$home" == "/" ]] && continue
  [[ ! -d "$home" ]] && continue

  while IFS= read -r item; do
    base="$(basename "$item")"

    # 의심 패턴이면 취약 근거
    if [[ "$base" =~ $SUSPICIOUS_REGEX ]]; then
      suspicious_items+=("$user:$item")
      continue
    fi

    # 화이트리스트 밖이면 수동 확인 필요 근거
    if [[ ! "$base" =~ $WHITELIST_REGEX ]]; then
      review_items+=("$user:$item")
    fi
  done < <(find "$home" -maxdepth 1 -name ".*" ! -name "." ! -name ".." 2>/dev/null)

done < /etc/passwd

# 2) /tmp, /var/tmp, /dev/shm 점검(의심 패턴만)
for d in "${CHECK_DIRS[@]}"; do
  [[ -d "$d" ]] || continue

  while IFS= read -r item; do
    base="$(basename "$item")"
    if [[ "$base" =~ $SUSPICIOUS_REGEX ]]; then
      suspicious_items+=("GLOBAL:$item")
    fi
  done < <(find "$d" -maxdepth 2 -name ".*" ! -name "." ! -name ".." 2>/dev/null)

done

# 3) 최종 판정 (우선순위: 취약 > 수동 확인 필요 > 양호)
if (( ${#suspicious_items[@]} > 0 )); then
  status="취약"
  current_state="의심스러운 숨김 파일/디렉토리가 발견되었습니다(제거 필요): ${suspicious_items[*]}"
elif (( ${#review_items[@]} > 0 )); then
  status="수동 확인 필요"
  current_state="홈 디렉토리에서 기본 목록 외 숨김 항목이 발견되었습니다(관리자 검토 필요): ${review_items[*]}"
else
  status="양호"
  current_state="불필요하거나 의심스러운 숨김 파일/디렉토리가 발견되지 않았습니다."
fi

printf "%s\n%s\n" "$status" "$current_state"
