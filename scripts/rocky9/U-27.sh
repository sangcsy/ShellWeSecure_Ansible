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
ENV_FILES=(".profile" ".bashrc" ".bash_profile" ".bash_logut" ".bash_history" ".kshrc" ".cshrc" ".login")

# 취약한 파일을 담을 변수
VULN_LIST=""
VULN_COUNT=0

# 1. /etc/passwd를 통해 실제 사용자 홈 디렉터리 순회
# 시스템 계정(UID 1000 미만, root 제외)은 일반적으로 무시하거나 필요 시 포함
while IFS=: read -r user x uid gid comment home shell; do
    # UID 1000 이상인 일반 사용자와 root 계정만 점검 (시스템 성격에 따라 조절 가능)
    if [ "$uid" -ge 1000 ] || [ "$uid" -eq 0 ]; then
        if [ -d "$home" ]; then
            for env_file in "${ENV_FILES[@]}"; do
                FILE_PATH="$home/$env_file"
                if [ -f "$FILE_PATH" ]; then
                    # 파일의 소유자(UID), 그룹 권한, 타인 권한 확인
                    # %u: 소유자 UID, %A: 권한(문자열), %U: 소유자명
                    OWNER_NAME=$(stat -c "%U" "$FILE_PATH")
                    PERM_STR=$(stat -c "%A" "$FILE_PATH") # 예: -rw-r--r--
                    
                    # 취약 조건 판단:
                    # 1. 소유자가 root나 본인이 아닌 경우
                    # 2. 그룹(5~7번째) 또는 타인(8~10번째)에게 쓰기(w) 권한이 있는 경우
                    GROUP_WRITE=$(echo "$PERM_STR" | cut -c 6)
                    OTHER_WRITE=$(echo "$PERM_STR" | cut -c 9)

                    IS_VULN=false
                    if [ "$OWNER_NAME" != "root" ] && [ "$OWNER_NAME" != "$user" ]; then
                        IS_VULN=true
                    fi
                    if [ "$GROUP_WRITE" = "w" ] || [ "$OTHER_WRITE" = "w" ]; then
                        IS_VULN=true
                    fi

                    if [ "$IS_VULN" = true ]; then
                        ((VULN_COUNT++))
                        VULN_LIST+="$FILE_PATH($OWNER_NAME/$PERM_STR) "
                    fi
                fi
            done
        fi
    fi
done < /etc/passwd

# 2. 결과 분석
if [ "$VULN_COUNT" -gt 0 ]; then
    STATUS="취약"
    SAMPLE=$(echo "$VULN_LIST" | awk '{print $1}')
    if [ "$VULN_COUNT" -gt 1 ]; then
        CURRENT_STATE="환경변수 파일 ${VULN_COUNT}개 설정 미흡 (${SAMPLE} 등...)"
    else
        CURRENT_STATE="환경변수 파일 설정 미흡 (${SAMPLE})"
    fi
else
    STATUS="양호"
    CURRENT_STATE="모든 사용자 환경변수 파일의 소유권 및 권한 설정이 양호함"
fi

# -----------------------------
# 3. 최종 출력 (Ansible 파싱용)
# -----------------------------
printf "%s\n%s\n" "$STATUS" "$CURRENT_STATE"