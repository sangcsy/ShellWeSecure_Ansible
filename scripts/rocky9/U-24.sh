#!/bin/bash

################################################################################
# KISA 취약점 분석: U-24 (Home Directory Only)
# 항목명: 사용자 환경변수 파일 소유자 및 권한 설정
# 점검 내용: 홈 디렉터리 내 환경변수 파일의 소유권과 쓰기 권한 점검
# 판단 기준:
#   양호: 소유자가 '본인' 또는 'root'이고, Group/Other에 쓰기 권한이 없는 경우
#   취약: 소유자가 타인이거나, Group/Other에 쓰기 권한이 부여된 경우
# 위험도: 상
################################################################################

status="양호"
current_state=""
vuln_reasons="" # 취약점 상세 내역 저장 (파일 생성 X)
checked_count=0

# 점검할 사용자 환경변수 파일 목록 (Rocky 9 기본 + 보안 위협 파일)
# 없을 수도 있지만, 있으면 반드시 체크해야 하는 파일들
CHECK_FILES=(
    ".bash_profile" 
    ".bashrc" 
    ".bash_logout"
    ".profile" 
    ".kshrc" 
    ".cshrc" 
    ".login" 
    ".exrc" 
    ".netrc"
)

# /etc/passwd에서 사용자 계정 정보 읽기
# 형식: user:x:uid:gid:comment:home:shell
while IFS=: read -r username _ uid gid _ home shell; do
    
    # 1. 홈 디렉터리가 실제로 존재하는지 확인
    # 2. 쉘이 /bin/false나 /sbin/nologin이 아닌 실제 로그인 가능한 계정인지 확인 (선택사항이나 보안상 전체 검사가 좋음)
    if [ -d "$home" ]; then
        
        for file in "${CHECK_FILES[@]}"; do
            target_file="$home/$file"

            if [ -f "$target_file" ]; then
                ((checked_count++))

                # 파일 정보 수집 (소유자, 8진수 권한)
                # %U:소유자명, %a:권한(예:644)
                file_info=$(stat -c "%U %a" "$target_file")
                f_owner=$(echo "$file_info" | awk '{print $1}')
                f_perm=$(echo "$file_info" | awk '{print $2}')

                is_vuln=false
                reason=""

                # [검사 1] 소유자 체크
                # 소유자는 반드시 'root' 이거나 '계정 본인(username)' 이어야 함
                if [[ "$f_owner" != "root" && "$f_owner" != "$username" ]]; then
                    is_vuln=true
                    reason+="[소유자불일치(실제:$f_owner)]"
                fi

                # [검사 2] 권한 체크 (Group/Other 쓰기 권한 확인)
                # 권한이 3자리(644) 또는 4자리(0644)일 수 있음. 뒤에서부터 파싱.
                # 예: 664 -> Group(6=rw)에 쓰기 있음 -> 취약
                
                # 권한 문자열에서 Group(뒤에서 2번째), Other(맨 뒤) 추출
                # 예: 644 -> g=4, o=4 / 666 -> g=6, o=6
                g_perm=${f_perm: -2:1} 
                o_perm=${f_perm: -1:1}

                # 비트 연산: 2(Write)가 포함되어 있는지 확인
                if (( g_perm & 2 )) || (( o_perm & 2 )); then
                    is_vuln=true
                    reason+="[쓰기권한노출($f_perm)]"
                fi

                # 취약점 발견 시 기록
                if [ "$is_vuln" = true ]; then
                    status="취약"
                    # 변수에 누적 기록 (줄바꿈 포함)
                    vuln_reasons="${vuln_reasons}\n - 계정: $username, 파일: $file, 원인: $reason"
                fi
            fi
        done
    fi

done < /etc/passwd

# 최종 결과 조합
if [ "$checked_count" -eq 0 ]; then
    # 환경변수 파일이 하나도 없는 경우 (매우 드묾)
    current_state="점검 대상 환경변수 파일이 발견되지 않음"
elif [ "$status" == "양호" ]; then
    current_state="모든 사용자(${checked_count}개 파일)의 환경변수 소유자 및 권한 양호"
else
    # 취약 발생 시
    current_state="사용자 환경변수 파일 설정 취약 발견"
fi

# 결과 출력
printf "%s\n%s\n" "$status" "$current_state"