import json
import sys
from pathlib import Path
from typing import Optional
from models.schemas import ActionStatusResponse, ActionProgress

CURRENT_FILE_PATH = Path(__file__).resolve()
BE_DIR = CURRENT_FILE_PATH.parents[2]
if str(BE_DIR) not in sys.path:
    sys.path.append(str(BE_DIR))

from core.config import settings

class ActionRepository:
    def __init__(self):
        # 파일 저장 경로 (환경에 맞게 수정하세요)
        self.base_dir = settings.ACTION_RESULTS_PATH

    def get_status(self, history_id: str) -> Optional[ActionStatusResponse]:
        """
        history_id에 해당하는 조치 이력 파일을 읽어 현재 상태 반환
        """
        file_path = self.base_dir / f"{history_id}.json"
        print(file_path)
        if not file_path.exists():
            return None

        try:
            with open(file_path, "r", encoding="utf-8") as f:
                data = json.load(f)

            # 데이터 파싱
            results = data.get("results", [])
            target_count = data.get("target_count", 0) # 시작 시 설정된 전체 조치 개수
            done_statuses = {"조치완료", "조치불필요", "조치실패", "롤백완료", "DRY-RUN", "SUCCESS", "FAIL", "FAILED"}
            completed_items = [
                r for r in results 
                if (r.get("ACTION_STATUS") or "").strip() in done_statuses
            ]
            current_count = len(completed_items)
            
            # 진행률 계산 (0으로 나누기 방지)
            percent = 0.0
            if target_count > 0:
                percent = round((current_count / target_count) * 100, 1)

            # 상태 계산: 상세 파일 status가 RUNNING이어도 항목이 모두 끝나면 SUCCESS로 간주
            status = data.get("status", "UNKNOWN")
            if target_count > 0 and current_count >= target_count:
                status = "SUCCESS"

            # 응답 객체 생성
            return ActionStatusResponse(
                historyId=data.get("id"),
                status=status,
                serverName=data.get("server_name", "Unknown"),
                progress=ActionProgress(
                    current=current_count,
                    total=target_count,
                    percent=percent
                ),
                results=results  # 실시간 업데이트된 결과 리스트 포함
            )

        except Exception as e:
            print(f"Error reading action status: {e}")
            return None
