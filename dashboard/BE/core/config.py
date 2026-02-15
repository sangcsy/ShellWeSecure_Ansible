from typing import List
from pathlib import Path
import os

_BASE_DIR = Path(__file__).resolve().parents[3]
_DOTENV_PATH = _BASE_DIR / "tools" / ".env"


def _load_env_file(path: Path) -> None:
    if not path.exists():
        return
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("export "):
            line = line[len("export "):].strip()
        if "=" not in line:
            continue
        key, value = line.split("=", 1)
        key = key.strip()
        value = value.strip().strip("\"").strip("'")
        if key:
            os.environ.setdefault(key, value)


_load_env_file(_DOTENV_PATH)

class Settings:
    PROJECT_NAME: str = "Security Vulnerability Dashboard"
    VERSION: str = "1.0.0"
    
    # 접근을 허용할 IP 리스트 (로컬 테스트용 IP 포함)
    ALLOWED_IPS: List[str] = ["127.0.0.1", "::1", "localhost"]
    
    # Base
    BASE_DIR: Path = _BASE_DIR

    # Ansible Paths
    ANSIBLE_PATH: Path = BASE_DIR / "ansible"
    PLAYBOOK_PATH: Path = ANSIBLE_PATH / "playbooks"
    INVENTORY_PATH: Path = ANSIBLE_PATH / "inventory" / "hosts.yml"

    # Docs & Data Paths
    DOC_PATH: Path = BASE_DIR / "docs"
    LOG_PATH: Path = DOC_PATH / "logs"

    SCAN_INDEX_PATH: Path = DOC_PATH / "scan" / "history_index.json"
    SCAN_RESULTS_PATH: Path = DOC_PATH / "scan" / "results"
    ACTION_INDEX_PATH: Path = DOC_PATH / "action" / "history_index.json"
    ACTION_RESULTS_PATH: Path = DOC_PATH / "action" / "results"
    METADATA_UNIX_CSV: Path = DOC_PATH / "requirements" / "UNIX.csv"
    DOTENV_PATH: Path = _DOTENV_PATH

    # Auth
    AUTH_SECRET_KEY: str = os.getenv("AUTH_SECRET_KEY", "")
    AUTH_ALGORITHM: str = os.getenv("AUTH_ALGORITHM", "HS256")
    AUTH_ACCESS_TOKEN_EXPIRE_MINUTES: int = int(os.getenv("AUTH_ACCESS_TOKEN_EXPIRE_MINUTES", "480"))
    AUTH_ADMIN_USERNAME: str = os.getenv("AUTH_ADMIN_USERNAME", "")
    AUTH_ADMIN_PASSWORD_HASH: str = os.getenv("AUTH_ADMIN_PASSWORD_HASH", "")
    
settings = Settings()

if __name__ == "__main__":
    print(settings.BASE_DIR)
    print(settings.DOC_PATH)
    print()
    print(settings.PLAYBOOK_PATH)
    print(settings.INVENTORY_PATH)
    print(settings.LOG_PATH)
    print(settings.SCAN_RESULTS_PATH)
