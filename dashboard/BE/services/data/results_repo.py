from collections import defaultdict
import json
from typing import Dict, List, Optional
from pathlib import Path
import sys

CURRENT_FILE_PATH = Path(__file__).resolve()
BE_DIR = CURRENT_FILE_PATH.parents[2]
if str(BE_DIR) not in sys.path:
    sys.path.append(str(BE_DIR))

from core.config import settings
from models.schemas import CategoryStat, HistoryStatistics, Vulnerability, Severity, VulnStatus, HomeStatus
from services.data.meta_repo import MetadataLoader

class ResultRepository:
    def __init__(self):
        self.base_path = settings.SCAN_RESULTS_PATH
        self.metadata_loader = MetadataLoader() # [NEW] 싱글톤 인스턴스

    def _get_file_path(self, history_id: str) -> Path:
        filename = f"{history_id}.json" if not history_id.endswith('.json') else history_id
        return self.base_path / filename

    def _map_severity(self, csv_severity: str) -> Severity:
        """CSV의 한글 중요도를 Enum으로 변환"""
        s = csv_severity.strip()
        if s == '상': return Severity.HIGH
        if s == '중': return Severity.MEDIUM
        if s == '하': return Severity.LOW
        return Severity.NONE # 기본값, 에러처리
    
    def _map_status(self, json_status: str) -> VulnStatus:
        """진단 결과 텍스트를 Enum으로 변환"""
        s = json_status.strip()
        if s == '양호': return VulnStatus.SAFE
        if s == '취약': return VulnStatus.VULNERABLE
        if '수동 확인 필요' in s: return VulnStatus.MANUAL_CHECK
        if 'SCRIPT' in s or 'NOT_FOUND' in s: return VulnStatus.SCRIPT_NOT_FOUND # 스크립트 없음 처리
        return VulnStatus.IMPOSSIBLE # 기본값, 에러처리
    
    def get_all(self, history_id: str) -> List[Vulnerability]:
        file_path = self._get_file_path(history_id)
        
        if not file_path.exists():
            print(f"⚠️ [ResultRepo] 파일이 없습니다: {file_path}")
            return []

        try:
            content = file_path.read_text(encoding='utf-8')
            raw_data = json.loads(content)
            
            # [변경점 1] 최상위가 Dict이므로 'RESULTS' 키를 통해 리스트에 접근
            # 만약 RESULTS 키가 없으면 빈 리스트 반환
            scan_results = raw_data.get('RESULTS', [])
            
            # [변경점 2] 전체 스캔 시간은 최상위 'TIMESTAMP'에서 가져옴
            global_date = raw_data.get('TIMESTAMP', '')

            result_list = []
            
            for item in scan_results:
                # [변경점 3] JSON 키 이름 변경 (CHECK_CODE, CURRENT_STATE 등)
                code = item.get('CHECK_CODE')
                status_str = item.get('STATUS', '')
                current_state = item.get('CURRENT_STATE', '')
                
                # 1. 메타데이터 조회
                meta = self.metadata_loader.get_info(code)

                # 2. 데이터 병합
                severity_enum = self._map_severity(meta.get('항목 중요도', ''))
                status_enum = self._map_status(status_str)

                title = meta.get('점검항목')
                category = meta.get('분류')

                vuln = Vulnerability(
                    id=f"{history_id}_{code}",
                    code=code,
                    title=title,
                    severity=severity_enum,
                    category=category,
                    status=status_enum,
                    discoveredDate=global_date, # 개별 날짜가 없으므로 전체 스캔 날짜 사용
                    
                    #TODO : 메타데이터(CSV)에 추가 정보(설명, 조치방안, 영향도) 채우기
                    description=meta.get('설명', ''),
                    recommendedState=meta.get('조치방안', ''),
                    operationalMeaning=meta.get('영향도', ''),
                    
                    currentState=current_state,
                    inspectionCode=code
                )
                result_list.append(vuln)

            return result_list

        except Exception as e:
            # 에러 발생 시 traceback을 보면 디버깅이 쉽습니다.
            import traceback
            traceback.print_exc()
            print(f"❌ [ResultRepo] 파싱 중 에러 발생 ({history_id}): {e}")
            return []
    
    def get_code(self, history_id: str, code: str) -> Vulnerability:
        all_results = self.get_all(history_id)
        for vuln in all_results:
            if vuln.code == code:
                return vuln

    def get_stats(self, history_id: str) -> HistoryStatistics:
        """
        [변경] Dict 대신 Pydantic 모델(HistoryStatistics) 반환
        """
        # 1. 전체 상세 데이터 가져오기 (이미 매핑된 Vulnerability 객체 리스트)
        items: List[Vulnerability] = self.get_all(history_id)

        # 2. 통계 계산 (Pythonic way)
        total_count = len(items)
        
        # Generator Expression을 사용하여 메모리 효율적으로 계산
        # '취약(VULNERABLE)'이면서 중요도가 '상(HIGH)'인 경우
        critical_count = sum(
            1 for item in items 
            if item.status == VulnStatus.VULNERABLE and item.severity == Severity.HIGH
        )
        
        # 전체 '취약(VULNERABLE)' 개수 (긴급 포함)
        vulnerable_count = sum(
            1 for item in items 
            if item.status == VulnStatus.VULNERABLE
        )
        
        # '양호(SAFE)' 개수
        good_count = sum(
            1 for item in items 
            if item.status == VulnStatus.SAFE
        )

        # 3. Pydantic 모델 생성 및 반환
        return HistoryStatistics(
            historyId=history_id,  # Schema의 필드명과 일치시킴
            total=total_count,
            critical=critical_count,
            vulnerable=vulnerable_count,
            good=good_count
        )

    def get_category(self, history_id: str) -> List[CategoryStat]:
        """
        [NEW] 특정 이력의 카테고리별 통계 리스트 반환
        """
        # 1. 전체 상세 데이터 가져오기
        items = self.get_all(history_id)

        # 2. 집계용 딕셔너리 초기화
        # 구조: { "계정 관리": {"total": 0, "vuln": 0, "good": 0}, ... }
        stats_map = defaultdict(lambda: {"total": 0, "vuln": 0, "good": 0})

        for item in items:
            # 카테고리 이름 (없으면 '기타')
            cat_name = item.category if item.category else "기타"
            
            # Total 증가
            stats_map[cat_name]["total"] += 1

            # 상태별 카운트
            if item.status == VulnStatus.VULNERABLE:
                stats_map[cat_name]["vuln"] += 1
            
            elif item.status == VulnStatus.SAFE:
                stats_map[cat_name]["good"] += 1

        # 3. List[CategoryStat]으로 변환
        result_list = []
        for name, counts in stats_map.items():
            stat = CategoryStat(
                category=name,
                total=counts["total"],
                vulnerable=counts["vuln"],
                good=counts["good"]
            )
            result_list.append(stat)

        # (선택) 카테고리 이름 순 정렬 (가나다순)
        result_list.sort(key=lambda x: x.category)

        return result_list

if __name__ == "__main__":
    repo = ResultRepository()
    
    test_id = "rocky9-server1_2026-02-12" 
    
    print(f"--- Fetching: {test_id} ---")
    data = repo.get_all(test_id)
    
    print(f"총 항목 수: {len(data)}")
    if data:
        first = data[0]
        print(f"\n[첫 번째 항목 예시]")
        print(f"Code: {first.code}")
        print(f"Title: {first.title}")     # CSV에서 왔는지 확인
        print(f"Status: {first.status}")   # JSON에서 왔는지 확인
        print(f"Severity: {first.severity}") # CSV 매핑 확인
        print(f"Current State: {first.currentState}")

    # 특정 코드 조회 테스트
    test_code = "U-01"
    vuln = repo.get_code(test_id, test_code)
    if vuln:
        print(f"\n--- Fetching code: {test_code} ---")
        print(f"Code: {vuln.code}")
        print(f"Title: {vuln.title}")
        print(f"Status: {vuln.status}")
        print(f"Severity: {vuln.severity}")
        print(f"Current State: {vuln.currentState}")
    else:
        print(f"Code {test_code} not found in results.")