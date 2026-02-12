import json
import uuid
import sys
from datetime import datetime
from pathlib import Path
from typing import List, Dict, Optional

CURRENT_FILE_PATH = Path(__file__).resolve()
BE_DIR = CURRENT_FILE_PATH.parents[2]
if str(BE_DIR) not in sys.path:
    sys.path.append(str(BE_DIR))

from core.config import settings
from models.schemas import HistoryItem, HistorySummary, HomeStatus

class HistoryRepository:
    def __init__(self):
        self.index_file = settings.HISTORY_INDEX_PATH
        self.result_dir = settings.RESULTS_PATH
        
        self._ensure_paths()

    def _ensure_paths(self):
        """파일 및 디렉토리 초기화"""
        if not self.result_dir.exists():
            self.result_dir.mkdir(parents=True, exist_ok=True)
            
        if not self.index_file.exists():
            self._save_index([])

    def _load_index(self) -> List[Dict]:
        """목록 파일 읽기"""
        try:
            content = self.index_file.read_text(encoding='utf-8')
            return json.loads(content) if content else []
        except (json.JSONDecodeError, FileNotFoundError):
            return []

    def _save_index(self, data: List[Dict]):
        """목록 파일 저장"""
        with open(self.index_file, 'w', encoding='utf-8') as f:
            json.dump(data, f, ensure_ascii=False, indent=2)

    def _save_detail(self, history_id: str, result_data: Dict):
        """[상세] 개별 결과 파일 저장 (history_id.json)"""
        file_path = self.result_dir / f"{history_id}.json"
        with open(file_path, 'w', encoding='utf-8') as f:
            json.dump(result_data, f, ensure_ascii=False, indent=2)

    def _load_detail(self, history_id: str) -> Dict:
        """[상세] 개별 결과 파일 읽기"""
        file_path = self.result_dir / f"{history_id}.json"
        if file_path.exists():
            try:
                return json.loads(file_path.read_text(encoding='utf-8'))
            except json.JSONDecodeError:
                return {}
        return {}

    def _record_to_schema(self, record: Dict) -> HistoryItem:
        # DB(dict) -> Pydantic 변환
        summary_data = record.get("summary", {})
        return HistoryItem(
            historyId=record["id"],
            serverId=record.get("server_id", "unknown"),
            serverName=record["server_name"],
            startedAt=record["timestamp"],
            durationSec=record.get("duration", 0),
            status=record["status"],
            summary=HistorySummary(
                total=summary_data.get("total", 0),
                vulnerable=summary_data.get("vulnerable", 0),
                critical=summary_data.get("critical", 0)
            )
        )

    # history_id 생성 (YYMMDD-HHMMSS-랜덤4자리)
    def generate_history_id(self) -> str:
        now_str = datetime.now().strftime("%y%m%d-%H%M%S")
        random_suffix = str(uuid.uuid4())[:4]
        return f"{now_str}-{random_suffix}"

    # ----------------------------------------------------------------
    # 1. 진단 시작 (Index에만 기록)
    # ----------------------------------------------------------------
    def create_record(self, history_id: str, server_id: str, server_name: str):
        new_record = {
            "id": history_id,
            "server_id": server_id,
            "server_name": server_name,
            "timestamp": datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
            "duration": 0,
            "status": "RUNNING",
            "summary": {"total": 0, "vulnerable": 0, "critical": 0}
        }
        
        # 목록 파일에만 추가 (빠름)
        data = self._load_index()
        data.append(new_record)
        self._save_index(data)

    # ----------------------------------------------------------------
    # 2. 진단 완료 (Detail 저장 + Index 업데이트)
    # ----------------------------------------------------------------
    def update_status(self, history_id: str, status: str, result_data: Dict = None):
        """
        1. 상세 결과는 results/{id}.json에 별도 저장
        2. 요약 정보만 계산해서 history_index.json 업데이트
        """
        
        # A. 상세 결과 파일 저장 (Ansible 원본 데이터)
        if result_data:
            self._save_detail(history_id, result_data)

        # B. 인덱스 파일 업데이트 (요약 정보)
        index_data = self._load_index()
        updated = False
        
        HIGH_RISK_CODES = {
            "U-01", "U-02", "U-03", "U-04", "U-05", "U-06", "U-14", # 계정관리
            "U-15", "U-16", "U-17", "U-18", "U-19", "U-20", "U-21", "U-22", "U-23", "U-24", "U-25", "U-26", "U-27", "U-28", "U-34", # 파일 및 디렉토리 관리
            "U-35", "U-36", "U-37", "U-38", "U-39", "U-40", "U-41", "U-42", "U-43", "U-44", "U-45", "U-46", "U-47", "U-49", "U-50", "U-59", "U-61", "U-64", # 서비스 관리
        }

        for item in index_data:
            if item['id'] == history_id:
                item['status'] = status
                
                # 소요 시간 계산
                try:
                    start = datetime.strptime(item['timestamp'], "%Y-%m-%d %H:%M:%S")
                    item['duration'] = (datetime.now() - start).seconds
                except:
                    item['duration'] = 0

                # 요약 통계 계산
                if result_data and "RESULTS" in result_data:
                    results = result_data["RESULTS"]
                    vulnerable = sum(1 for r in results if r.get("STATUS") == "취약")
                    critical = sum(1 for r in results if r.get("STATUS") == "취약" and r.get("CHECK_CODE") in HIGH_RISK_CODES)
                    
                    item['summary'] = {
                        "total": len(results),
                        "vulnerable": vulnerable,
                        "critical": critical
                    }
                
                updated = True
                break
        
        if updated:
            self._save_index(index_data)

    # ----------------------------------------------------------------
    # 3. 조회 (Index만 읽음 -> 빠름!)
    # ----------------------------------------------------------------
    def get_all(self) -> List[HistoryItem]:
        data = self._load_index()
        sorted_data = sorted(data, key=lambda x: x.get('timestamp', ''), reverse=True)
        return [self._record_to_schema(item) for item in sorted_data]

    # ----------------------------------------------------------------
    # 4. 상세 조회 (Index + Detail 파일 병합)
    # ----------------------------------------------------------------
    def get_by_id_with_detail(self, history_id: str) -> Optional[Dict]:
        """
        이 메서드는 프론트엔드 '상세 페이지'에서 호출용
        Index 정보 + Detail 파일 내용(RESULTS)을 합쳐서 리턴
        """
        # 1. 기본 정보 찾기
        index_data = self._load_index()
        target_item = next((item for item in index_data if item['id'] == history_id), None)
        
        if not target_item:
            return None
            
        # 2. 상세 파일 읽기
        detail_data = self._load_detail(history_id)
        
        # 3. 병합 (item에 results 추가)
        # 얕은 복사로 원본 보호
        merged = target_item.copy()
        merged["detail"] = detail_data  # 전체 Ansible 결과를 'detail' 키에 넣음
        
        return merged