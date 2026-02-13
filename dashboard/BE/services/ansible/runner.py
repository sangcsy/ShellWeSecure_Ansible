import os
import sys
import subprocess
import yaml
from pathlib import Path
from typing import List, Optional
from dotenv import load_dotenv

CURRENT_FILE_PATH = Path(__file__).resolve()
BE_DIR = CURRENT_FILE_PATH.parents[2]
if str(BE_DIR) not in sys.path:
    sys.path.append(str(BE_DIR))

from core.config import settings
from services.data.history_repo import HistoryRepository
from models.schemas import JobType

load_dotenv(dotenv_path=settings.DOTENV_PATH)
history_repo = HistoryRepository()

def _resolve_vault_password_file() -> str:
    """
    Vault 비밀번호 파일 경로를 우선순위대로 찾는다.
    1) ANSIBLE_VAULT_PASSWORD_FILE
    2) ~/.ansible/vault_pass.txt
    """
    env_path = os.getenv("ANSIBLE_VAULT_PASSWORD_FILE", "").strip()
    candidates = [env_path, str(Path.home() / ".ansible" / "vault_pass.txt")]

    for candidate in candidates:
        if candidate and Path(candidate).expanduser().exists():
            return str(Path(candidate).expanduser())
    return ""


def __run_cmd(command: List[str], history_id: str, job_type: JobType, result_path: str = None) -> bool:
    """Ansible 명령어 실행 공통 함수"""

    env_vars = os.environ.copy()
    if result_path:
        env_vars["RESULT_PATH"] = str(result_path)
    try:
        subprocess.Popen(
            command,
            cwd=str(settings.ANSIBLE_PATH),
            env=env_vars,
            # stdout=subprocess.DEVNULL,
            # stderr=subprocess.DEVNULL
        )
        return True
    except subprocess.CalledProcessError as e:
        print(f"[ERROR] Ansible 명령어 실행 실패: {e}")
        history_repo.update_status(history_id, job_type, "FAIL")
        return False

# --------------------------------------------------
# 특정 서버에 대해 점검 실행
# --------------------------------------------------
def run_scan(server_name: str, target_codes: Optional[List[str]] = None) -> str:
    history_id = history_repo.generate_history_id()
    history_repo.create_record(
        history_id,
        server_name,
        job_type=JobType.SCAN,
        target_codes=target_codes
    )

    api_url = f"http://localhost:8000/api/v1/scan/check_result/{history_id}"

    extra_vars = f"history_id={history_id} api_url={api_url} job_type=SCAN"
    if target_codes:
        extra_vars += f" target_codes={','.join(target_codes)}"

    command = [
        "ansible-playbook", str(settings.PLAYBOOK_PATH / "simple_check.yml"),
        "-i", str(settings.INVENTORY_PATH),
        "--limit", server_name,
        "-e", extra_vars
    ]
    __run_cmd(command, history_id, JobType.SCAN, result_path=str(settings.SCAN_RESULTS_PATH))
    return history_id

# --------------------------------------------------
# 특정 서버에 대해 조치 실행 #TODO 확인 필요
# --------------------------------------------------
def run_action(server_name: str, action_codes: List[str]) -> str:
    """
    조치 실행: 별도 History 기록 없이 실행만 함 (필요 시 로직 추가) / 이행점검에 대한 게 있어야 될듯?
    """
    history_id = history_repo.generate_history_id()
    history_repo.create_record(history_id, server_name, job_type=JobType.ACTION, target_codes=action_codes)

    api_url = f"http://localhost:8000/api/v1/action/check_result/{history_id}"

    extra_vars = f"history_id={history_id} api_url={api_url} target_codes={','.join(action_codes)} job_type=ACTION"

    command = [
        "ansible-playbook", str(settings.PLAYBOOK_PATH / "simple_action.yml"),
        "-i", str(settings.INVENTORY_PATH),
        "-l", server_name,
        "-e", extra_vars
    ]

    vault_password_file = _resolve_vault_password_file()
    if vault_password_file:
        command.extend(["--vault-password-file", vault_password_file])
    else:
        print("⚠️ [Runner] Vault 비밀번호 파일을 찾지 못했습니다. (ANSIBLE_VAULT_PASSWORD_FILE 또는 ~/.ansible/vault_pass.txt)")

    __run_cmd(command, history_id, JobType.ACTION, result_path=str(settings.ACTION_RESULTS_PATH))

    return history_id

# --------------------------------------------------
# 유틸리티: 서버 목록 가져오기
# --------------------------------------------------
def get_server_list() -> List[str]:
    """인벤토리 파일에서 서버 목록을 정확하게 추출 (PyYAML 사용)"""
    if not settings.INVENTORY_PATH.exists():
        return []

    servers = set()
    try:
        with open(settings.INVENTORY_PATH, "r", encoding="utf-8") as f:
            data = yaml.safe_load(f)

        def extract_hosts(node):
            if isinstance(node, dict):
                if 'hosts' in node:
                    for host_name in node['hosts'].keys():
                        servers.add(host_name)
                for key, value in node.items():
                    if key != 'vars':
                        extract_hosts(value)

        if data:
            extract_hosts(data)
    except Exception as e:
        print(f"⚠️ [Runner] 인벤토리 파싱 실패: {e}")

    return sorted(list(servers))

if __name__ == "__main__":
    print(get_server_list())
