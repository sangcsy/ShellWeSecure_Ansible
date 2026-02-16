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
        
        # 매칭되지 않는 상태값은 FE 스키마 호환을 위해 '실패'로 처리
        return HomeStatus.FAILED

    def _normalize_summary(self, summary_data: Dict, job_type: JobType) -> Dict:
        """
        저장 포맷 차이(legacy/new)와 job_type 차이를 흡수해
        HistorySummary 스키마(total, vulnerable, critical)로 정규화한다.
        """
        total = int(summary_data.get("total", 0) or 0)
        if job_type == JobType.SCAN:
            vulnerable = int(summary_data.get("vulnerable", summary_data.get("failed", 0)) or 0)
            critical = int(summary_data.get("critical", 0) or 0)
            return {"total": total, "vulnerable": vulnerable, "critical": critical}
        return {"total": total, "vulnerable": 0, "critical": 0}
    
    def _record_to_schema(self, record: Dict) -> HistoryItem:
        summary_data = record.get("summary", {})
        j_type = JobType(record.get("job_type", "SCAN"))
        normalized_summary = self._normalize_summary(summary_data, j_type)
        server_name = record["server_name"]
        display_name = record.get("display_name") or server_name
        
        return HistoryItem(
            historyId=record["id"],
            serverName=server_name,
            displayName=display_name,
            jobType=j_type,
            startedAt=record["timestamp"],
            durationSec=record.get("duration", 0),
            status= self._map_status(record["status"]),
            summary=HistorySummary(
                total=normalized_summary["total"],
                vulnerable=normalized_summary["vulnerable"],
                critical=normalized_summary["critical"]
            )
        )

    def generate_history_id(self) -> str:
        now_str = datetime.now().strftime("%y%m%d-%H%M%S")
        random_suffix = str(uuid.uuid4())[:4]
        return f"{now_str}-{random_suffix}"

    # ----------------------------------------------------------------
    # 1. 생성 (Create) - JobType 필수
    # ----------------------------------------------------------------
    def create_record(
        self,
        history_id: str,
        server_name: str,
        job_type: JobType = JobType.SCAN,
        target_codes: List[str] = None,
        scan_context: Optional[str] = None,
        execution_mode: Optional[str] = None,
    ):
        
        # # 1. 저장할 경로 결정
        # index_file, _ = self._get_paths(job_type)
        
        # new_record = {
        #     "id": history_id,
        #     "server_name": server_name,
        #     "job_type": job_type.value, # Enum -> str 저장
        #     "timestamp": datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
        #     "duration": 0,
        #     "status": "RUNNING",
        #     "summary": {"total": 0, "vulnerable": 0, "critical": 0}
        # }
        
        # # 2. 해당 타입의 인덱스 파일에 추가
        # data = self._load_json(index_file)
        # data.append(new_record)
        # self._save_json(index_file, data)

        # 1. 저장할 경로 결정 (index_file: 목록 파일, result_dir: 상세 결과 저장 폴더)
        index_file, result_dir = self._get_paths(job_type)
        
        # 2. 메인 인덱스(목록)에 추가할 레코드 생성
        if job_type == JobType.SCAN:
            summary = {"total": 0, "vulnerable": 0, "critical": 0}
        else:
            summary = {"total": len(target_codes) if target_codes else 0, "success": 0, "failed": 0}

        scan_scope = "partial" if (job_type == JobType.SCAN and target_codes) else "full"
        display_name = server_name
        if job_type == JobType.SCAN and target_codes:
            if scan_context == "post_action":
                scan_scope = "partial_post_action"
                display_name = f"{server_name} [조치 후 재점검 {len(target_codes)}개]"
            elif scan_context == "post_rollback":
                scan_scope = "partial_post_rollback"
                display_name = f"{server_name} [롤백 후 재점검 {len(target_codes)}개]"
            else:
                scan_scope = "partial"
                display_name = f"{server_name} [부분 재점검 {len(target_codes)}개]"

        new_record = {
            "id": history_id,
            "server_name": server_name,
            "display_name": display_name,
            "job_type": job_type.value,
            "scan_scope": scan_scope if job_type == JobType.SCAN else None,
            "scan_context": scan_context if job_type == JobType.SCAN else None,
            "execution_mode": execution_mode if job_type == JobType.ACTION else None,
            "requested_codes": target_codes if target_codes else [],
            "timestamp": datetime.now().strftime("%Y-%m-%d %H:%M:%S"),
            "duration": 0,
            "status": "RUNNING",
            "summary": summary
        }
        
        # 3. 메인 인덱스 파일 업데이트
        data = self._load_json(index_file)
        data.append(new_record)
        self._save_json(index_file, data)

        # ---------------------------------------------------------
        # ✅ [핵심 추가] ACTION 모드일 경우, 상세 결과 파일을 미리 생성 (Pre-fill)
        # ---------------------------------------------------------
        if job_type == JobType.ACTION and target_codes:
            detail_file_path = result_dir / f"{history_id}.json"
            
            # 초기화할 항목 리스트 생성
            initial_results = []
            for code in target_codes:
                initial_results.append({
                    "CHECK_CODE": code,
                    "ACTION_STATUS": "PENDING",    # 아직 실행 전
                    "CURRENT_STATE": "조치 대기 중...",
                    "TIMESTAMP": ""
                })

            # 껍데기 파일 내용
            detail_data = {
                "id": history_id,
                "server_name": server_name,
                "status": "RUNNING",
                "start_time": new_record["timestamp"],
                "target_count": len(target_codes),
                "results": initial_results  # 여기에 PENDING 상태로 미리 채워둠
            }

            # 파일 생성 (이제 백엔드나 프론트가 읽어도 404 에러 안 남)
            self._save_json(detail_file_path, detail_data)
            print(f"📄 [Repo] 조치 초기 파일 생성 완료: {detail_file_path}")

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
            target_item['duration'] = int((datetime.now() - start).total_seconds())
        except:
            target_item['duration'] = 0

        # Summary 계산
        if result_data and "RESULTS" in result_data:
            results = result_data["RESULTS"]

            vulnerable = sum(1 for r in results if r.get("STATUS") == "취약")
            critical = sum(1 for r in results if r.get("STATUS") == "취약" and r.get("CHECK_CODE") in HIGH_RISK_CODES)
            
            target_item['summary'] = {
                "total": len(results),
                "vulnerable": vulnerable,
                "critical": critical
            }

        # 점검 중 임계치 초과로 긴급 중단된 경우 홈/히스토리 표시명을 명시적으로 변경
        if job_type == JobType.SCAN and result_data and "RESULTS" in result_data:
            results = result_data.get("RESULTS", [])
            overloaded_during_scan = any(
                isinstance(item, dict)
                and str(item.get("STATUS", "")).strip().upper() == "SKIPPED"
                and "점검 중 시스템 부하 임계치 초과" in str(item.get("CURRENT_STATE", "")).strip()
                for item in results
            )
            if overloaded_during_scan:
                server_name = str(target_item.get("server_name", "")).strip() or str(target_item.get("display_name", "")).strip()
                if server_name:
                    target_item["display_name"] = f"{server_name} [점검 중 시스템 부하 임계치 초과]"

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
            target_item['duration'] = int((datetime.now() - start).total_seconds())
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
        
        # ✅ [수정 1] create_record와 동일하게 소문자 'results' 키 사용
        results = data.get("results", [])

        # 2. 해당 코드(code)를 가진 항목 찾기 (PENDING 상태인 항목 찾기)
        # enumerate를 사용하여 인덱스(target_idx)를 확보
        target_idx = next((i for i, r in enumerate(results) if r.get("CHECK_CODE") == code), -1)

        # ✅ [수정 2] Ansible Payload에서 상세 메시지 추출 로직
        # Ansible Payload 구조: {"CHECK_CODE": "...", "STATUS": "...", "RESULTS": [{"CURRENT_STATE": "...", ...}]}
        # 여기서 'RESULTS' 리스트 안의 첫 번째 요소가 실제 메시지를 담고 있음.
        
        detail_info = {}
        if "RESULTS" in item_result and isinstance(item_result["RESULTS"], list) and len(item_result["RESULTS"]) > 0:
            detail_info = item_result["RESULTS"][0]

        # 상태값이 비어있는 경우(스크립트 출력 이상 등) 방어 처리
        normalized_status = (item_status or "").strip() or "조치실패"

        # 업데이트할 데이터 준비
        new_state_msg = (
            detail_info.get("CURRENT_STATE")
            or item_result.get("CURRENT_STATE")
            or "상세 정보 없음"
        )
        timestamp = (
            item_result.get("TIMESTAMP")
            or detail_info.get("TIMESTAMP")
            or ""
        )

        if target_idx != -1:
            # A. 이미 목록에 있으면 -> 해당 인덱스의 값을 갱신 (PENDING -> SUCCESS/FAIL)
            results[target_idx]["ACTION_STATUS"] = normalized_status   # 상태 변경
            results[target_idx]["CURRENT_STATE"] = new_state_msg # 메시지 변경
            results[target_idx]["TIMESTAMP"] = timestamp         # 시간 기록
            
            # Ansible이 보낸 통짜 데이터(item_result)를 덮어쓰지 말고, 필요한 필드만 업데이트해야 깔끔함
            print(f"✅ [Repo] Updated existing item {code} to {normalized_status}")
        else:
            # B. 목록에 없으면 -> 새로 추가 (혹시 모를 예외 상황)
            new_item = {
                "CHECK_CODE": code,
                "ACTION_STATUS": normalized_status,
                "CURRENT_STATE": new_state_msg,
                "TIMESTAMP": timestamp
            }
            results.append(new_item)
            print(f"✅ [Repo] Appended new item {code}")

        # 3. 변경된 리스트 다시 저장
        # ✅ [수정 3] 소문자 키 'results'에 저장
        data["results"] = results

        # 4. 전체 완료 여부에 따라 상세 파일 status 갱신
        DONE_STATUSES = {"조치완료", "조치불필요", "조치실패", "롤백완료", "DRY-RUN", "SUCCESS", "FAIL", "FAILED"}
        FAIL_STATUSES = {"조치실패", "FAIL", "FAILED"}
        if results and all((r.get("ACTION_STATUS") or "").strip() in DONE_STATUSES for r in results):
            has_failed = any((r.get("ACTION_STATUS") or "").strip() in FAIL_STATUSES for r in results)
            data["status"] = "FAIL" if has_failed else "SUCCESS"
        else:
            data["status"] = "RUNNING"

        self._save_json(detail_file, data)

        # 5. 모든 항목이 완료되었으면 인덱스 파일의 상태도 갱신
        if data.get("status") in {"SUCCESS", "FAIL"}:
            index_file, _ = self._get_paths(job_type)
            index_data = self._load_json(index_file)
            target_item = next((item for item in index_data if item['id'] == history_id), None)
            if target_item:
                target_item['status'] = data.get("status")
                try:
                    start = datetime.strptime(target_item['timestamp'], "%Y-%m-%d %H:%M:%S")
                    target_item['duration'] = int((datetime.now() - start).total_seconds())
                except:
                    target_item['duration'] = 0
                self._save_json(index_file, index_data)
                print(f"✅ [Repo] Index status updated to {data.get('status')} for {history_id}")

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
    
    def get_latest_per_server(self, job_type: JobType=JobType.SCAN) -> List[HistoryItem]:
        """
        [대시보드용] 각 서버별로 가장 최근 이력을 HistoryItem 객체 리스트로 반환
        """
        # 1. 파일 로드
        index_file, _ = self._get_paths(job_type)
        if not index_file.exists():
            return []

        raw_data = self._load_json(index_file)

        # 2. 서버별 최신 데이터 필터링
        latest_map = {}
        for row in raw_data:
            server_name = row.get("server_name")
            current_ts = row.get("timestamp", "")
            
            if not server_name:
                continue
                
            if server_name not in latest_map:
                latest_map[server_name] = row
            else:
                existing_ts = latest_map[server_name].get("timestamp", "")
                if current_ts > existing_ts:
                    latest_map[server_name] = row

        # 3. 데이터 변환 (영어 -> 한글 매핑)
        result_list = []
        
        # ✅ 상태 변환용 매핑 테이블 정의
        status_mapping = {
            "SUCCESS": "완료",
            "COMPLETED": "완료",
            "RUNNING": "진행중",
            "FAIL": "실패",
            "FAILED": "실패"
        }

        for row in latest_map.values():
            try:
                # DB에 저장된 영어 상태값 가져오기
                raw_status = row.get("status", "FAIL").upper()
                
                # 매핑 테이블에서 한글 상태값으로 변환 (없으면 '실패' 처리)
                # HomeStatus Enum이 있다면 HomeStatus(korean_status)로 감싸도 됩니다.
                korean_status = status_mapping.get(raw_status, "실패")
                
                # HistoryItem 생성
                item = HistoryItem(
                    historyId=row.get("id"),
                    serverName=row.get("server_name"),
                    displayName=(row.get("display_name") or row.get("server_name")),
                    jobType=job_type,
                    startedAt=row.get("timestamp"),
                    durationSec=int(row.get("duration", 0)),
                    
                    # ✅ 변환된 한글 상태값 주입
                    status=korean_status, 
                    summary=HistorySummary(**self._normalize_summary(row.get("summary", {}), job_type))
                )
                result_list.append(item)
            except Exception as e:
                print(f"⚠️ 데이터 변환 중 에러 발생 (Server: {row.get('server_name')}): {e}")
                continue

        # 4. 서버 이름 순 정렬
        result_list.sort(key=lambda x: x.serverName)
        
        return result_list
