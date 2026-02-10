#!/bin/bash

# 1. 경로 설정
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
ENV_FILE="$SCRIPT_DIR/.env"
ANSIBLE_DIR="$PROJECT_ROOT/ansible"
VAULT_PASS_FILE="$HOME/.ansible/vault_pass.txt"

echo "--------------------------------------------------"
echo "🚀 [Step 1] 환경 변수 로드 및 Vault 체크"
echo "--------------------------------------------------"

# 환경 변수 로드
if [ -f "$ENV_FILE" ]; then
    export $(grep -v '^#' "$ENV_FILE" | grep -v '^$' | xargs)
    echo "✅ .env 로드 완료"
else
    echo "❌ [Error] .env 파일이 없습니다." && exit 1
fi

# Vault 비밀번호 파일 체크
if [ -f "$VAULT_PASS_FILE" ]; then
    echo "✅ Vault 비밀번호 파일을 찾았습니다."
    # 파일이 있으면 옵션을 비워서 ansible.cfg 설정을 따르게 함
    VAULT_OPT="" 
else
    echo "⚠️  [Warning] Vault 파일을 찾을 수 없습니다 ($VAULT_PASS_FILE). 직접 입력 모드로 전환합니다."
    # 파일이 없으면 강제로 물어보는 옵션 추가
    VAULT_OPT="--ask-vault-pass"
fi

# 결과 디렉토리 설정 (로그 및 파일 저장용)
if [ -n "$ANSIBLE_RESULT_PATH" ]; then
    # 1. 절대 경로 생성 ($PROJECT_ROOT 기준)
    export RESULT_PATH="$PROJECT_ROOT/$ANSIBLE_RESULT_PATH"

    # 2. 폴더가 없으면 자동 생성 (mkdir -p)
    if [ ! -d "$RESULT_PATH" ]; then
        echo "📁 결과 저장 폴더를 생성합니다: $RESULT_PATH"
        mkdir -p "$RESULT_PATH"
    fi
fi

# 2. 실행
cd "$ANSIBLE_DIR" || exit

echo -e "\n🚀 [Step 2] SSH 키 배포 및 Sudo 설정 통합 실행"
# host_vars에 있는 변수들을 자동으로 읽어오므로 파일명만 지정하면 끝!
ansible-playbook playbooks/init_ssh.yml $VAULT_OPT
ansible-playbook playbooks/init_sudo.yml $VAULT_OPT

echo -e "\n✨ 설정 완료! 'source tools/setup.sh'로 환경 변수를 적용하세요."