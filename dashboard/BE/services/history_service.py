import json
import uuid
from pathlib import Path
from datetime import datetime, timezone
from typing import List

# 모델 import (경로는 실제 프로젝트 구조에 맞게 수정해주세요)
from models.schemas import HistoryItem, HistorySummary, HomeStatus 
from services.ansible_runner import get_ansible_server_list
from services.log_service import get_last_log

# 경로 설정
BASE_DIR = Path(__file__).resolve().parent.parent.parent.parent
RESULT_DIR = BASE_DIR / "docs" / "results"

def calculate_duration(start_str: str, end_str: str) -> int:
    """두 ISO 시간 문자열 사이의 초(seconds) 차이를 계산"""
    try:
        start = datetime.fromisoformat(start_str)
        end = datetime.fromisoformat(end_str)
        return int((end - start).total_seconds())
    except:
        return 0

def get_server_latest_history() -> List[HistoryItem]:
    """
    모든 서버의 최신 진단 이력을 HistoryItem 모델 리스트로 반환합니다.
    """
    servers = get_ansible_server_list()
    history_items = []
    
    # 현재 시간 (타임아웃 판단용)
    now = datetime.now()

    for server in servers:
        # --- A. 데이터 조회 ---
        last_log = get_last_log(server) # 요청 로그 (JSONL)
        
        # 결과 파일 (JSON) 찾기
        json_files = sorted(RESULT_DIR.glob(f"{server}_*.json"))
        last_result_file = json_files[-1] if json_files else None
        
        result_data = {}
        if last_result_file:
            try:
                with open(last_result_file, "r", encoding="utf-8") as f:
                    result_data = json.load(f)
            except:
                pass

        # --- B. 변수 초기화 ---
        history_id = str(uuid.uuid4())
        started_at = now.isoformat()
        duration_sec = 0
        
        # 모델 기본값
        status = HomeStatus.COMPLETED 
        total_cnt = 0
        vuln_cnt = 0
        critical_cnt = 0

        # 시간 파싱
        log_time = None
        result_time = None
        
        if last_log:
            try:
                log_time = datetime.fromisoformat(last_log["timestamp"])
                started_at = last_log["timestamp"]
            except: pass
            
        if result_data:
            try:
                ts = result_data.get("TIMESTAMP")
                if ts:
                    result_time = datetime.fromisoformat(ts)
            except: pass


        # --- C. 상태 판별 로직 ---
        
        # 1. 로그가 있고, 결과 파일보다 최신인 경우 (진행중 or 실패)
        if log_time and (not result_time or log_time > result_time):
            time_diff = (now - log_time).total_seconds()
            
            # 5분(300초) 이상 결과가 안 나오면 실패로 간주
            if time_diff > 300:
                status = HomeStatus.FAILED
                history_id = f"{server}_FAILED_{int(now.timestamp())}"
                duration_sec = 300 # 타임아웃 시간
            else:
                # 5분 이내면 진행중
                status = HomeStatus.IN_PROGRESS
                history_id = f"{server}_RUNNING"
                duration_sec = int(time_diff) # 현재까지 걸린 시간

        # 2. 결과 파일이 존재하고 최신인 경우 (완료)
        elif result_data:
            status = HomeStatus.COMPLETED
            history_id = f"{server}_{result_data.get('TIMESTAMP')}"
            
            # Duration: 로그가 있다면 (종료시간 - 시작시간), 없다면 0
            if log_time and result_time:
                duration_sec = int((result_time - log_time).total_seconds())
                # 혹시 음수가 나오면 0 처리 (로그 시간 오차 보정)
                duration_sec = max(0, duration_sec)
            else:
                duration_sec = 0 # 로그 없이 파일만 있는 경우

            # 결과 요약 계산
            results = result_data.get("RESULTS", [])
            total_cnt = len(results)
            
            # '취약', 'VULNERABLE', '점검 불가' 등을 Vulnerable로 카운트
            vuln_cnt = sum(1 for r in results if r.get("status") in ["취약", "VULNERABLE", "FAILED", "점검 불가"])
            
            # Critical: 현재는 구분 기준이 없으므로 Vulnerable과 동일하게 처리하거나 0으로 설정
            # 추후 U-01.py 등에서 'severity': 'HIGH' 같은 필드를 주면 분리 가능
            critical_cnt = 0 
            
            # 결과 파일 시간을 시작 시간으로 사용 (화면 표시용)
            started_at = result_data.get("TIMESTAMP", started_at)

        # 3. 데이터가 아예 없는 경우 (최초 상태)
        else:
            status = HomeStatus.COMPLETED # 또는 별도의 NONE 상태가 없다면 COMPLETED 처리
            history_id = f"NEW_{server}"
            started_at = "-"
            duration_sec = 0


        # --- D. HistoryItem 생성 ---
        summary_obj = HistorySummary(
            total=total_cnt,
            vulnerable=vuln_cnt,
            critical=critical_cnt
        )

        item = HistoryItem(
            historyId=history_id,
            serverId=server,      # ID가 따로 없다면 이름 사용
            serverName=server,
            startedAt=started_at,
            durationSec=duration_sec,
            status=status,
            summary=summary_obj
        )
        
        history_items.append(item)

    return history_items