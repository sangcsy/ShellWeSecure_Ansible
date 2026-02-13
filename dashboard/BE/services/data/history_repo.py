import json
import uuid
import sys
from datetime import datetime
from pathlib import Path
from typing import List, Dict, Optional, Tuple, Union

CURRENT_FILE_PATH = Path(__file__).resolve()
BE_DIR = CURRENT_FILE_PATH.parents[2]
if str(BE_DIR) not in sys.path:
    sys.path.append(str(BE_DIR))

from core.config import settings
from models.schemas import HistoryItem, HistorySummary, HomeStatus, JobType, DashboardGlobalStats

class HistoryRepository:
    def __init__(self):
        self._ensure_paths()

    def _get_paths(self, job_type: JobType) -> Tuple[Path, Path]:
        """
        JobType에 따른 인덱스 파일 경로와 결과 디렉토리 경로를 반환
        예: (docs/scan/history_index.json, docs/scan/results)
        """
        type_str = job_type.value.lower() # "scan" or "action"
        type_dir = settings.DOC_PATH / type_str
        
        index_file = type_dir / "history_index.json"
        result_dir = type_dir / "results"
        
        return index_file, result_dir

    def _ensure_paths(self):
        """초기화: SCAN, ACTION 각각의 폴더 생성"""
        for job_type in [JobType.SCAN, JobType.ACTION]:
            index_file, result_dir = self._get_paths(job_type)
            
            if not result_dir.exists():
                result_dir.mkdir(parents=True, exist_ok=True)
            
            if not index_file.exists():
                self._save_json(index_file, [])

    # ----------------------------------------------------------------
    # [공통] JSON 읽기/쓰기 헬퍼
    # ----------------------------------------------------------------
    def _load_json(self, path: Path) -> Union[List[Dict], Dict]:
        if not path.exists():
            return []
        try:
            content = path.read_text(encoding='utf-8')
            return json.loads(content) if content else []
        except (json.JSONDecodeError, FileNotFoundError):
            return []

    def _save_json(self, path: Path, data: Union[List[Dict], Dict]):
        with open(path, 'w', encoding='utf-8') as f:
            json.dump(data, f, ensure_ascii=False, indent=2)

    # ----------------------------------------------------------------
    # 스키마 변환
    # ----------------------------------------------------------------
    def _map_status(self, raw_status: str) -> str:
        """
        영문 상태값(Ansible/DB)을 프론트엔드용 한글(Enum)로 변환
        Pydantic 유효성 검사를 통과하기 위해 반드시 '완료', '진행중', '실패' 중 하나를 반환
        """
        s = raw_status.upper().strip() # 대소문자 무시 및 공백 제거
        
        if s in ['SUCCESS', 'OK', 'PASS', '완료']:
            return HomeStatus.SUCCESS
        elif s in ['RUNNING', 'PROCESS', '진행중']:
            return HomeStatus.RUNNING
        elif s in ['FAIL', 'FAILED', 'ERROR', '실패']:
            return HomeStatus.FAILED
        
        # 매칭되는 게 없으면 기본적으로 '실패' (또는 '진행중') 처리
        return "매칭 안됨"
    
    def _record_to_schema(self, record: Dict) -> HistoryItem:
        summary_data = record.get("summary", {})
        j_type = JobType(record.get("job_type", "SCAN"))
        
        return HistoryItem(
            historyId=record["id"],
            serverName=record["server_name"],
            jobType=j_type,
            startedAt=record["timestamp"],
            durationSec=record.get("duration", 0),
            status= self._map_status(record["status"]),
            summary=HistorySummary(
                total=summary_data.get("total", 0),
                vulnerable=summary_data.get("vulnerable", 0),
                critical=summary_data.get("critical", 0)
            )
        )

    def generate_history_id(self) -> str:
        now_str = datetime.now().strftime("%y%m%d-%H%M%S")
        random_suffix = str(uuid.uuid4())[:4]
        return f"{now_str}-{random_suffix}"

    # ----------------------------------------------------------------
    # 1. 생성 (Create) - JobType 필수
    # ----------------------------------------------------------------
    def create_record(self, history_id: str, server_name: str, job_type: JobType = JobType.SCAN):
        
        # 1. 저장할 경로 결정
        index_file, _ = self._get_paths(job_type)
        
        new_record = {
            "id": history_id,
            "server_name": server_name,
            "job_type": job_type.value, # Enum -> str 저장
            "timestamp": datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
            "duration": 0,
            "status": "RUNNING",
            "summary": {"total": 0, "vulnerable": 0, "critical": 0}
        }
        
        # 2. 해당 타입의 인덱스 파일에 추가
        data = self._load_json(index_file)
        data.append(new_record)
        self._save_json(index_file, data)

    # ----------------------------------------------------------------
    # 2. 업데이트 (Update) - ID로 타입 역추적
    # ----------------------------------------------------------------
    def update_status(self, history_id: str, job_type: JobType, status: str, result_data: Dict = None):
        # 1. SCAN, ACTION 순회하며 ID 찾기
        index_file, result_dir = self._get_paths(job_type)

        index_data = self._load_json(index_file)
        target_item = next((item for item in index_data if item['id'] == history_id), None)

        if not target_item:
            print(f"❌ [Repo] Update failed: {history_id} not found in {job_type.value}")
            return
        
        # 2. 상세 파일 저장 (찾은 경로에)
        if result_data:
            detail_file = result_dir / f"{history_id}.json"
            self._save_json(detail_file, result_data)

        # 3. 요약 정보 업데이트 (High Risk 로직 등)
        HIGH_RISK_CODES = {
            "U-01", "U-02", "U-03", "U-04", "U-05", "U-06", "U-14",
            "U-15", "U-16", "U-17", "U-18", "U-19", "U-20", "U-21", "U-22", "U-23", "U-24", "U-25", "U-26", "U-27", "U-28", "U-34",
            "U-35", "U-36", "U-37", "U-38", "U-39", "U-40", "U-41", "U-42", "U-43", "U-44", "U-45", "U-46", "U-47", "U-49", "U-50", "U-59", "U-61", "U-64",
        }

        target_item['status'] = status
        
        # Duration 계산
        try:
            start = datetime.strptime(target_item['timestamp'], "%Y-%m-%d %H:%M:%S")
            target_item['duration'] = (datetime.now() - start).seconds
        except:
            target_item['duration'] = 0

        # Summary 계산
        if result_data and "RESULTS" in result_data:
            results = result_data["RESULTS"]

            HIGH_RISK_CODES = {
                "U-01", "U-02", "U-03", "U-04", "U-05", "U-06", "U-14",
                "U-15", "U-16", "U-17", "U-18", "U-19", "U-20", "U-21", "U-22", "U-23", "U-24", "U-25", "U-26", "U-27", "U-28", "U-34",
                "U-35", "U-36", "U-37", "U-38", "U-39", "U-40", "U-41", "U-42", "U-43", "U-44", "U-45", "U-46", "U-47", "U-49", "U-50", "U-59", "U-61", "U-64",
            }

            vulnerable = sum(1 for r in results if r.get("STATUS") == "취약")
            critical = sum(1 for r in results if r.get("STATUS") == "취약" and r.get("CHECK_CODE") in HIGH_RISK_CODES)
            
            target_item['summary'] = {
                "total": len(results),
                "vulnerable": vulnerable,
                "critical": critical
            }

        self._save_json(index_file, index_data)

    def update_only_status(self, history_id: str, job_type: JobType, status: str):
        """
        [Light] 결과 파일 없이 상태(Status)만 빠르게 변경
        사용처: 실행 실패(Fail), 타임아웃, 취소 등
        """
        index_file, _ = self._get_paths(job_type)
        
        # 1. 인덱스 파일 로드
        index_data = self._load_json(index_file)
        
        # 2. 타겟 찾기
        target_item = next((item for item in index_data if item['id'] == history_id), None)
        
        if not target_item:
            print(f"❌ [Repo] Status update failed: {history_id} not found")
            return

        # 3. 상태 업데이트
        target_item['status'] = status

        # 4. 종료 시간 계산 (실패/취소 시점)
        try:
            start = datetime.strptime(target_item['timestamp'], "%Y-%m-%d %H:%M:%S")
            target_item['duration'] = (datetime.now() - start).seconds
        except:
            target_item['duration'] = 0

        # 5. 저장
        self._save_json(index_file, index_data)

    def update_single_item_status(self, history_id: str, job_type: JobType, code: str, item_status: str, item_result: Dict):
        """
        [Task 단위 업데이트] 상세 결과 파일 내에서 특정 코드(code)의 상태만 갱신
        Ansible이 한 항목 끝날 때마다 호출함.
        """
        _, result_dir = self._get_paths(job_type)
        detail_file = result_dir / f"{history_id}.json"

        if not detail_file.exists():
            print(f"❌ [Repo] File not found: {detail_file}")
            return

        # 1. 기존 상세 파일 로드
        data = self._load_json(detail_file)
        results = data.get("RESULTS", [])

        # 2. 해당 코드(code)를 가진 항목 찾기
        target_idx = next((i for i, r in enumerate(results) if r.get("CHECK_CODE") == code), -1)

        if target_idx != -1:
            # A. 이미 목록에 있으면 -> 업데이트 (덮어쓰기)
            # 기존 데이터에 새 데이터를 병합 (새 데이터 우선)
            results[target_idx].update(item_result)
            results[target_idx]["STATUS"] = item_status  # 상태 강제 업데이트
            print(f"✅ [Repo] Updated item {code} to {item_status}")
        else:
            # B. 목록에 없으면 -> 새로 추가 (Append)
            # (혹시 초기화가 안 된 항목이 들어올 경우를 대비)
            item_result["CHECK_CODE"] = code
            item_result["STATUS"] = item_status
            results.append(item_result)
            print(f"✅ [Repo] Appended new item {code}")

        # 3. 변경된 리스트 다시 저장
        data["RESULTS"] = results
        self._save_json(detail_file, data)

    # ----------------------------------------------------------------
    # 3. 전체 조회 (SCAN + ACTION 병합 or 필터링)
    # ----------------------------------------------------------------
    def get_all(self, job_type: Optional[JobType] = None) -> List[HistoryItem]:
        all_records = []
        
        # job_type이 지정되면 그것만, 아니면 둘 다 읽기
        target_types = [job_type] if job_type else [JobType.SCAN, JobType.ACTION]
        
        for j_type in target_types:
            index_file, _ = self._get_paths(j_type)
            data = self._load_json(index_file)
            all_records.extend(data)
            
        # 최신순 정렬
        sorted_data = sorted(all_records, key=lambda x: x.get('timestamp', ''), reverse=True)
        
        return [self._record_to_schema(item) for item in sorted_data]


    # ----------------------------------------------------------------
    # 4. 상세 조회
    # ----------------------------------------------------------------
    def get_status_only(self, history_id: str, job_type: JobType = None) -> Optional[Dict]:
        """
        [Polling용] 상세 파일 안 읽고, 인덱스에서 상태만 빠르게 조회
        """
        # 스캔/액션 중 어디에 있는지 모르므로 둘 다 찾아봄 (혹은 job_type을 인자로 받아도 됨)
        for j_type in [JobType.SCAN, JobType.ACTION]:
            index_file, _ = self._get_paths(j_type)
            if not index_file.exists():
                continue

            index_data = self._load_json(index_file)
            found = next((item for item in index_data if item['id'] == history_id), None)
            
            if found:
                return {
                    "historyId": found['id'],
                    "status": found['status']
                }
        
        return None
    
    # ----------------------------------------------------------------
    # 5. Home 통계 조회
    # ----------------------------------------------------------------
    def get_global_stats(self) -> DashboardGlobalStats:
        """
        [대시보드 상단] 전체 점검 이력에 대한 상태별 카운트 (전체/완료/진행중/실패)
        """
        index_file, _ = self._get_paths(JobType.SCAN)
        history_list = self._load_json(index_file)
        
        total = len(history_list)
        success = 0
        running = 0
        fail = 0

        for record in history_list:
            print(record)
            status = self._map_status(record.get("status", ""))

            if status == "완료":
                success += 1
            elif status == "진행중":
                running += 1
            elif status == "실패":
                fail += 1 

        return DashboardGlobalStats(
            totalHistory=total,
            successCount=success,
            runningCount=running,
            failCount=fail
        )