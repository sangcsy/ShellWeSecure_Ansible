#!/bin/bash

# ============================================================
# Ansible 취약점 점검 환경 설정 스크립트
# - Vault 기반 비밀번호 인증 사용
# - 대상 서버에 SSH 키/sudoers 설정 불필요
# ============================================================

# source로 실행되었는지 확인
(return 0 2>/dev/null) && SOURCED=1 || SOURCED=0

# 에러 발생 시 종료 함수
exit_script() {
    if [ $SOURCED -eq 1 ]; then
        return $1  # source로 실행된 경우 return 사용
    else
        exit $1    # 직접 실행된 경우 exit 사용
    fi
}

# 1. 경로 설정
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
ENV_FILE="$SCRIPT_DIR/.env"
ANSIBLE_DIR="$PROJECT_ROOT/ansible"
VAULT_PASS_FILE="$HOME/.ansible/vault_pass.txt"

echo "=========================================="
echo "🔧 Ansible 취약점 점검 환경 설정"
echo "=========================================="

# 2. 환경 변수 로드
echo -e "\n[Step 1] 환경 변수 로드"
if [ -f "$ENV_FILE" ]; then
    export $(grep -v '^#' "$ENV_FILE" | grep -v '^$' | xargs)
    echo "✅ .env 파일 로드 완료"
else
    echo "❌ [Error] .env 파일이 없습니다: $ENV_FILE"
    exit_script
fi

# 3. Vault 비밀번호 파일 체크
echo -e "\n[Step 2] Vault 설정 확인"
if [ -f "$VAULT_PASS_FILE" ]; then
    echo "✅ Vault 비밀번호 파일 발견: $VAULT_PASS_FILE"
    VAULT_OPT="" # ansible.cfg의 vault_password_file 설정 사용
else
    echo "⚠️  Vault 비밀번호 파일 없음. 대화형 입력 모드로 전환합니다."
    VAULT_OPT="--ask-vault-pass"
fi

# 4. 결과 저장 디렉토리 설정
echo -e "\n[Step 3] 결과 저장 경로 설정"
if [ -n "$ANSIBLE_RESULT_PATH" ]; then
    export RESULT_PATH="$PROJECT_ROOT/$ANSIBLE_RESULT_PATH"
    
    if [ ! -d "$RESULT_PATH" ]; then
        echo "📁 결과 디렉토리 생성: $RESULT_PATH"
        mkdir -p "$RESULT_PATH"
    else
        echo "✅ 결과 디렉토리 확인: $RESULT_PATH"
    fi
else
    echo "⚠️  ANSIBLE_RESULT_PATH 환경 변수가 설정되지 않았습니다."
fi

# 5. Ansible 인벤토리 연결 테스트 (선택사항)
echo -e "\n[Step 4] 대상 서버 연결 테스트 (선택)"
read -p "연결 테스트를 수행하시겠습니까? (y/N): " -n 1 -r
echo
if [[ $REPLY =~ ^[Yy]$ ]]; then
    cd "$ANSIBLE_DIR" || exit_script
    echo "🔍 ping 테스트 실행 중... (타임아웃: 5초)"
    
    # 타임아웃 5초 설정으로 ping 실행
    timeout 5s ansible linux -m ping $VAULT_OPT -T 5
    
    RESULT=$?
    if [ $RESULT -eq 0 ]; then
        echo "✅ 모든 서버 연결 성공!"
    elif [ $RESULT -eq 124 ]; then
        echo "⏱️  타임아웃 발생: 일부 서버가 5초 내에 응답하지 않았습니다."
        echo "❌ 꺼져있거나 접근 불가능한 서버가 있습니다."
        exit_script
    else
        echo "❌ 일부 서버 연결 실패. host_vars의 비밀번호를 확인하세요."
        exit_script
    fi
fi

# 6. 완료 메시지
echo -e "\n=========================================="
echo "✨ 환경 설정 완료!"
echo "=========================================="
echo ""