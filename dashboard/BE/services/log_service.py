import json
from datetime import datetime
from pathlib import Path

# 로그 파일 위치: docs/logs/history.jsonl
BASE_DIR = Path(__file__).resolve().parent.parent.parent.parent
LOG_DIR = BASE_DIR / "docs" / "logs"
LOG_FILE = LOG_DIR / "history.jsonl"

def append_log(server_name: str, status: str, message: str = ""):
    """
    진단 요청 이력을 로그 파일에 추가합니다.
    status: REQUESTED, SUCCESS, FAILED
    """
    if not LOG_DIR.exists():
        LOG_DIR.mkdir(parents=True, exist_ok=True)

    entry = {
        "timestamp": datetime.now().isoformat(), # 2026-02-12T15:00:00
        "server_name": server_name,
        "status": status,
        "message": message
    }

    try:
        with open(LOG_FILE, "a", encoding="utf-8") as f:
            f.write(json.dumps(entry, ensure_ascii=False) + "\n")
    except Exception as e:
        print(f"❌ 로그 기록 실패: {e}")

def get_last_log(server_name: str):
    """특정 서버의 가장 최근 로그를 가져옵니다."""
    if not LOG_FILE.exists():
        return None
        
    last_entry = None
    try:
        with open(LOG_FILE, "r", encoding="utf-8") as f:
            for line in f:
                data = json.loads(line)
                if data["server_name"] == server_name or data["server_name"] == "all":
                    last_entry = data
    except Exception:
        pass
    return last_entry