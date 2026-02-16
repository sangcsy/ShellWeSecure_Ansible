import os
import sys
import subprocess
import re
import yaml
from pathlib import Path
from typing import Dict, List, Optional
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
ENV_LOOKUP_PATTERN = re.compile(r"\{\{\s*lookup\(\s*['\"]env['\"]\s*,\s*['\"]([^'\"]+)['\"]\s*\)\s*\}\}")


def _normalize_execution_mode(execution_mode: Optional[str]) -> str:
    mode = (execution_mode or "normal").strip().lower()
    return "availability" if mode == "availability" else "normal"


def _scan_playbook_for_mode(execution_mode: Optional[str]) -> str:
    mode = _normalize_execution_mode(execution_mode)
    return "check.yml" if mode == "availability" else "simple_check.yml"


def _action_playbook_for_mode(execution_mode: Optional[str], action_mode: str) -> str:
    # rollback은 simple_action 경로만 지원한다.
    if action_mode == "rollback":
        return "simple_action.yml"
    mode = _normalize_execution_mode(execution_mode)
    return "action.yml" if mode == "availability" else "simple_action.yml"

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


def __run_cmd(command: List[str], history_id: str, job_type: JobType) -> bool:
    """Ansible 명령어 실행 공통 함수"""

    env_vars = os.environ.copy()
    try:
        subprocess.Popen(
            command,
            cwd=str(settings.ANSIBLE_PATH),
            env=env_vars,
            # stdout=subprocess.DEVNULL,
            # stderr=subprocess.DEVNULL
        )
        return True
    except Exception as e:
        print(f"[ERROR] Ansible 명령어 실행 실패: {e}")
        history_repo.update_status(history_id, job_type, "FAIL")
        return False

# --------------------------------------------------
# 특정 서버에 대해 점검 실행
# --------------------------------------------------
def run_scan(
    server_name: str,
    target_codes: Optional[List[str]] = None,
    scan_context: Optional[str] = None,
    execution_mode: Optional[str] = None,
) -> str:
    history_id = history_repo.generate_history_id()
    history_repo.create_record(
        history_id,
        server_name,
        job_type=JobType.SCAN,
        target_codes=target_codes,
        scan_context=scan_context,
    )

    api_url = f"http://localhost:8000/api/v1/scan/check_result/{history_id}"

    extra_vars = f"history_id={history_id} api_url={api_url} job_type=SCAN"
    if target_codes:
        extra_vars += f" target_codes={','.join(target_codes)}"

    playbook_name = _scan_playbook_for_mode(execution_mode)
    command = [
        "ansible-playbook", str(settings.PLAYBOOK_PATH / playbook_name),
        "-i", str(settings.INVENTORY_PATH),
        "--limit", server_name,
        "-e", extra_vars
    ]
    __run_cmd(command, history_id, JobType.SCAN)
    return history_id

# --------------------------------------------------
# 특정 서버에 대해 조치 실행 #TODO 확인 필요
# --------------------------------------------------
def run_action(
    server_name: str,
    action_codes: List[str],
    mode: str = "apply",
    rollback_history_id: Optional[str] = None,
    execution_mode: Optional[str] = None,
) -> str:
    """
    조치 실행: 별도 History 기록 없이 실행만 함 (필요 시 로직 추가) / 이행점검에 대한 게 있어야 될듯?
    """
    normalized_execution_mode = _normalize_execution_mode(execution_mode)
    history_id = history_repo.generate_history_id()
    history_repo.create_record(
        history_id,
        server_name,
        job_type=JobType.ACTION,
        target_codes=action_codes,
        execution_mode=normalized_execution_mode,
    )

    api_url = f"http://localhost:8000/api/v1/action/check_result/{history_id}"

    safe_mode = (mode or "apply").strip().lower()
    if safe_mode not in {"apply", "dry-run", "rollback"}:
        safe_mode = "apply"

    extra_vars = (
        f"history_id={history_id} "
        f"api_url={api_url} "
        f"target_codes={','.join(action_codes)} "
        f"job_type=ACTION "
        f"mode={safe_mode}"
    )
    if rollback_history_id:
        extra_vars += f" rollback_history_id={rollback_history_id}"

    playbook_name = _action_playbook_for_mode(normalized_execution_mode, safe_mode)
    command = [
        "ansible-playbook", str(settings.PLAYBOOK_PATH / playbook_name),
        "-i", str(settings.INVENTORY_PATH),
        "-l", server_name,
        "-e", extra_vars
    ]

    vault_password_file = _resolve_vault_password_file()
    if vault_password_file:
        command.extend(["--vault-password-file", vault_password_file])
    else:
        print("⚠️ [Runner] Vault 비밀번호 파일을 찾지 못했습니다. (ANSIBLE_VAULT_PASSWORD_FILE 또는 ~/.ansible/vault_pass.txt)")

    __run_cmd(command, history_id, JobType.ACTION)

    return history_id

# --------------------------------------------------
# 유틸리티: 서버 목록 가져오기
# --------------------------------------------------
def _resolve_inventory_host(value: object) -> str:
    raw = str(value or "").strip()
    if not raw:
        return ""
    match = ENV_LOOKUP_PATTERN.fullmatch(raw)
    if not match:
        return raw
    env_key = match.group(1)
    return os.getenv(env_key, "").strip()


def _format_os_label(group_name: str) -> str:
    key = (group_name or "").strip()
    if not key:
        return ""
    return key[0].upper() + key[1:]


def get_server_inventory() -> List[Dict[str, str]]:
    """
    인벤토리 파일에서 서버 목록과 표시용 정보(IP/OS)를 추출한다.
    """
    if not settings.INVENTORY_PATH.exists():
        return []

    servers_by_name: Dict[str, Dict[str, str]] = {}
    try:
        with open(settings.INVENTORY_PATH, "r", encoding="utf-8") as f:
            data = yaml.safe_load(f)

        def extract_hosts(node: object, group_hint: str = "") -> None:
            if isinstance(node, dict):
                hosts = node.get("hosts")
                if isinstance(hosts, dict):
                    for host_name, host_vars in hosts.items():
                        vars_dict = host_vars if isinstance(host_vars, dict) else {}
                        resolved_ip = _resolve_inventory_host(vars_dict.get("ansible_host"))
                        os_label = _format_os_label(group_hint)

                        current = servers_by_name.get(host_name, {
                            "id": host_name,
                            "name": host_name,
                            "ip": "",
                            "os": "",
                        })
                        if resolved_ip:
                            current["ip"] = resolved_ip
                        if os_label:
                            current["os"] = os_label
                        servers_by_name[host_name] = current

                children = node.get("children")
                if isinstance(children, dict):
                    for child_name, child_value in children.items():
                        extract_hosts(child_value, group_hint=child_name or group_hint)

                for key, value in node.items():
                    if key in {"vars", "hosts", "children"}:
                        continue
                    extract_hosts(value, group_hint=key or group_hint)

        if data:
            extract_hosts(data)
    except Exception as e:
        print(f"⚠️ [Runner] 인벤토리 파싱 실패: {e}")

    return [servers_by_name[name] for name in sorted(servers_by_name.keys())]


def get_server_list() -> List[str]:
    """인벤토리 파일에서 서버 목록을 추출한다."""
    return [item["name"] for item in get_server_inventory()]

if __name__ == "__main__":
    print(get_server_list())
