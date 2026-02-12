from typing import List
from pathlib import Path

class Settings:
    PROJECT_NAME: str = "Security Vulnerability Dashboard"
    VERSION: str = "1.0.0"
    
    # 접근을 허용할 IP 리스트 (로컬 테스트용 IP 포함)
    ALLOWED_IPS: List[str] = ["127.0.0.1", "::1", "localhost"]
    
    # Base
    BASE_DIR: Path = Path(__file__).resolve().parents[3]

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
    DOTENV_PATH: Path = BASE_DIR / "tools" / ".env"
    
settings = Settings()

if __name__ == "__main__":
    print(settings.BASE_DIR)
    print(settings.DOC_PATH)
    print()
    print(settings.PLAYBOOK_PATH)
    print(settings.INVENTORY_PATH)
    print(settings.LOG_PATH)
    print(settings.SCAN_RESULTS_PATH)