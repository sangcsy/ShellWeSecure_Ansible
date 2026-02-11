#!/bin/bash

################################################################################
# KISA 취약점 분석: U-27 (Rocky 9)
# 항목명: 사용자 환경변수 파일 소유자 및 권한 설정
# 점검 내용: 홈 디렉터리 내 환경변수 파일의 소유권과 쓰기 권한 점검
# 판단 기준:
#   양호: 소유자가 '본인' 또는 'root'이고, Group/Other에 쓰기 권한이 없는 경우
#   취약: 소유자가 타인이거나, Group/Other에 쓰기 권한이 부여된 경우
# 위험도: 상
################################################################################

# 결과 변수 초기화
STATUS="양호"
CURRENT_STATE="모든 사용자 환경변수 파일의 소유권 및 권한 설정이 양호함"

# 점검 대상 파일 패턴
ENV_FILES=(".profile" ".bashrc" ".bash_profile" ".bash_logout" ".kshrc" ".cshrc" ".login")

# 취약한 파일을 담을 변수
VULN_LIST=""
VULN_COUNT=0

# 1. /etc/passwd를 통해 실제 사용자 홈 디렉터리 순회
# 시스템 계정(UID 1000 미만, root 제외)은 일반적으로 무시하거나 필요 시 포함
while IFS=: read -r user _ uid _ _ home shell; do

  # 로그인 불가능 계정 제외
  if [[ "$shell" == */nologin || "$shell" == */false ]]; then
    continue
  fi

  # 홈 디렉터리 존재 여부 확인
  if [ ! -d "$home" ]; then
    continue
  fi

  for env_file in "${ENV_FILES[@]}"; do
    FILE_PATH="$home/$env_file"

    if [ -f "$FILE_PATH" ]; then

      OWNER=$(stat -c "%U" "$FILE_PATH" 2>/dev/null)
      PERM=$(stat -c "%a" "$FILE_PATH" 2>/dev/null)

      # stat 실패 시 skip
      [[ -z "$OWNER" || -z "$PERM" ]] && continue

      IS_VULN=false

      # ------------------------------------------------------------
      # [1] 소유자 점검
      # ------------------------------------------------------------
      if [[ "$OWNER" != "root" && "$OWNER" != "$user" ]]; then
        IS_VULN=true
      fi

      # ------------------------------------------------------------
      # [2] 권한 점검 (QA 포인트 4 반영)
      # → 문자열(-rw-r--r--) 대신 숫자 권한 기반 비트 연산
      # ------------------------------------------------------------
      G_PERM=$(( (PERM / 10) % 10 ))
      O_PERM=$(( PERM % 10 ))

      if (( G_PERM & 2 )) || (( O_PERM & 2 )); then
        IS_VULN=true
      fi

      # ------------------------------------------------------------
      # 취약 항목 기록
      # ------------------------------------------------------------
      if [ "$IS_VULN" = true ]; then
        ((VULN_COUNT++))
        # JSON 파싱 안정성을 위해 한 개만 샘플로 저장
        if [ -z "$VULN_SAMPLE" ]; then
          VULN_SAMPLE="$FILE_PATH"
        fi
      fi

    fi
  done

done < /etc/passwd

# 2. 결과 분석
if [ "$VULN_COUNT" -gt 0 ]; then
  STATUS="취약"
  if [ "$VULN_COUNT" -gt 1 ]; then
    CURRENT_STATE="환경변수 파일 ${VULN_COUNT}개 설정 미흡 (${VULN_SAMPLE} 등)"
  else
    CURRENT_STATE="환경변수 파일 설정 미흡 (${VULN_SAMPLE})"
  fi
else
  STATUS="양호"
  CURRENT_STATE="모든 사용자 환경변수 파일의 소유권 및 권한 설정이 양호함"
fi

# -----------------------------
# 3. 최종 출력 (Ansible 파싱용)
# -----------------------------
printf "%s\n%s\n" "$STATUS" "$CURRENT_STATE"