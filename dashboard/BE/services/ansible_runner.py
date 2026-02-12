import subprocess
import sys
import os
import json
from pathlib import Path
from dotenv import dotenv_values # .env 파일 로드용
from services.log_service import append_log

# --- 경로 설정 ---
# 현재 파일: .../dashboard/BE/services/ansible_runner.py
CURRENT_FILE = Path(__file__).resolve()
BE_DIR = CURRENT_FILE.parent.parent         # .../dashboard/BE
DASHBOARD_DIR = BE_DIR.parent               # .../dashboard
PROJECT_ROOT = DASHBOARD_DIR.parent         # .../AutoEver_Automated_Diagnostics

# 실행 위치 및 설정 파일 경로
ANSIBLE_DIR = PROJECT_ROOT / "ansible"      # .../ansible
ENV_FILE_PATH = PROJECT_ROOT / "tools" / ".env"  # .../tools/.env

def run_ansible_playbook(server_name: str):
    """
    Ansible Playbook을 실행합니다.
    tools/.env 파일의 환경 변수를 로드하여 함께 전달합니다.
    """
    
    # 1. Ansible 폴더 확인
    if not ANSIBLE_DIR.exists():
        print(f"❌ Error: Ansible 폴더를 찾을 수 없습니다: {ANSIBLE_DIR}")
        return

    # 2. .env 파일 로드 및 환경 변수 병합
    # 현재 시스템의 환경 변수(PATH 등)를 복사
    my_env = os.environ.copy()
    
    if ENV_FILE_PATH.exists():
        print(f"📄 .env 파일 로드 중: {ENV_FILE_PATH}")
        # .env 파일 내용을 딕셔너리로 읽어옴
        config = dotenv_values(ENV_FILE_PATH)
        # 기존 환경 변수에 .env 내용 추가 (업데이트)
        my_env.update(config)
    else:
        print(f"⚠️ Warning: .env 파일을 찾을 수 없습니다: {ENV_FILE_PATH}")

    # 3. 명령어 구성
    cmd = [
        "ansible-playbook",
        "playbooks/simple-check.yml",
        "--limit", server_name
    ]

    print(f"🚀 [Ansible] 진단 시작: {server_name}")
    print(f"📂 실행 위치: {ANSIBLE_DIR}")
    print("📝 진단 요청 로그 기록 중...")
    append_log(server_name, "REQUESTED", "전체 진단 작업 시작")
    # (디버깅용) 해당 서버의 IP가 환경 변수에 잘 들어갔는지 확인
    # 예: ROCKY9_S1_IP 같은 변수가 있는지 체크
    # print(f"🔍 환경 변수 체크: {my_env.get('ROCKY9_S1_IP', 'NOT FOUND')}")

    try:
        # 4. 서브프로세스로 실행 (env 옵션 중요!)
        result = subprocess.run(
            cmd,
            cwd=str(ANSIBLE_DIR),
            capture_output=True,
            text=True,
            encoding='utf-8',
            env=my_env
        )

        # 5. 결과 로그 출력
        if result.returncode == 0:
            print("✅ [Ansible] 실행 성공")
        else:
            print("❌ [Ansible] 실행 실패")
            print("--- STDOUT ---")
            print(result.stdout)
            print("--- STDERR ---")
            print(result.stderr)

    except Exception as e:
        print(f"❌ [Ansible] 시스템 에러 발생: {e}")

def run_all_diagnostics_task():
    """
    모든 인벤토리 서버에 대해 Ansible Playbook을 병렬로 실행합니다.
    """
    # 1. 대상 서버 리스트 가져오기 (로그 출력용)
    all_servers = get_ansible_server_list()
    if not all_servers:
        print("❌ Error: 진단할 서버 리스트가 비어 있습니다.")
        return

    print(f"📢 전체 서버 진단 시작 (총 {len(all_servers)}대)")
    print(f"📋 대상 목록: {', '.join(all_servers)}")
    print("📝 진단 요청 로그 기록 중...")
    for server in all_servers:
        append_log(server, "REQUESTED", "전체 진단 작업 시작")

    # 2. .env 환경 변수 로드 (기존 로직 유지)
    my_env = os.environ.copy()
    if ENV_FILE_PATH.exists():
        config = dotenv_values(ENV_FILE_PATH)
        my_env.update(config)
    
    # 3. 명령어 구성 (target_host를 'all'로 설정)
    # --limit all을 주면 인벤토리의 모든 서버를 타겟팅합니다.
    cmd = [
        "ansible-playbook",
        "playbooks/simple-check.yml",
        "--limit", "all"
    ]

    print(f"🚀 [Ansible] 전체 서버 병렬 진단 프로세스 가동")
    
    try:
        # 4. 실행 (병렬 실행을 위해 포크 수는 ansible.cfg 설정을 따름)
        result = subprocess.run(
            cmd,
            cwd=str(ANSIBLE_DIR),
            capture_output=True,
            text=True,
            encoding='utf-8',
            env=my_env
        )

        # 5. 결과 처리
        if result.returncode == 0:
            print(f"✅ [Ansible] 전체 서버 진단 완료")
        else:
            print(f"❌ [Ansible] 진단 중 일부 또는 전체 실패")
            print("--- STDERR ---")
            print(result.stderr)

    except Exception as e:
        print(f"❌ [Ansible] 시스템 에러 발생: {e}")

def get_ansible_server_list():
    # 인벤토리 파일 경로 (본인의 환경에 맞게 수정)
    INVENTORY_PATH = "inventory/hosts.yml"
    my_env = os.environ.copy()
    try:
        result = subprocess.run(
            ["ansible-inventory", "-i", str(INVENTORY_PATH), "--list"],
            cwd=str(ANSIBLE_DIR), # 실행 위치 고정
            capture_output=True,
            text=True,
            check=True,
            encoding='utf-8',
            env=my_env
        )

        inventory_data = json.loads(result.stdout)
        
        # 'all' 그룹 안의 'hosts' 리스트 추출
        # 또는 'servers' 등 특정 그룹이 있다면 해당 그룹을 타겟팅
        server_list = inventory_data.get('all', {}).get('hosts', [])
        
        # 만약 그룹별로 관리된다면 '_meta' -> 'hostvars' 키를 확인하는 것이 더 정확할 수 있습니다.
        if not server_list:
            server_list = list(inventory_data.get('_meta', {}).get('hostvars', {}).keys())
            
        return server_list

    except Exception as e:
        print(f"Error fetching server list: {e}")
        return []
