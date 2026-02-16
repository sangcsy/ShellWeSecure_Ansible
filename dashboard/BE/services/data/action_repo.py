import json
import sys
from pathlib import Path
from typing import Optional
from models.schemas import ActionStatusResponse, ActionProgress, ActionRecentSession

CURRENT_FILE_PATH = Path(__file__).resolve()
BE_DIR = CURRENT_FILE_PATH.parents[2]
if str(BE_DIR) not in sys.path:
    sys.path.append(str(BE_DIR))

from core.config import settings

class ActionRepository:
    def __init__(self):
        # 파일 저장 경로 (환경에 맞게 수정하세요)
        self.base_dir = settings.ACTION_RESULTS_PATH
        self.rollback_backup_requirements = {
            "U-01": ["sshd_config.bak"],
            "U-03": ["faillock.meta", "faillock_conf.bak"],
            "U-04": ["etc_passwd.bak"],
            "U-12": ["etc_profile.bak"],
            "U-13": ["u13_encrypt.meta", "login_defs.bak"],
            "U-16": ["etc_passwd.meta"],
            "U-18": ["etc_shadow.meta"],
            "U-19": ["etc_hosts.meta"],
            "U-21": ["syslog_conf.meta"],
            "U-22": ["etc_services.meta"],
            "U-30": ["etc_profile_umask.bak"],
            "U-34": ["finger_service.meta"],
            "U-41": ["autofs_service.meta"],
            "U-43": ["nis_service.meta"],
            "U-44": ["tftp_talk_service.meta"],
            "U-52": ["telnet_service.meta"],
            "U-62": ["banner_backup.meta"],
            "U-63": ["sudoers.meta"],
        }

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

            # simple_action 형식(results/target_count)과 legacy 형식(RESULTS/CHECK_COUNT/ACTION_COUNT) 모두 수용
            results = data.get("results")
            if not isinstance(results, list):
                results = data.get("RESULTS", [])
            if not isinstance(results, list):
                results = []

            normalized_results = []
            for item in results:
                if not isinstance(item, dict):
                    continue
                if "CURRENT_STATE" not in item and "ACTION_DETAIL" in item:
                    patched = dict(item)
                    patched["CURRENT_STATE"] = patched.get("ACTION_DETAIL")
                    normalized_results.append(patched)
                else:
                    normalized_results.append(item)
            results = normalized_results

            target_count = (
                int(data.get("target_count", 0) or 0)
                or int(data.get("CHECK_COUNT", 0) or 0)
                or int(data.get("ACTION_COUNT", 0) or 0)
                or len(results)
            )
            done_statuses = {"조치완료", "조치불필요", "조치실패", "롤백완료", "DRY-RUN", "SUCCESS", "FAIL", "FAILED"}
            failed_statuses = {"조치실패", "FAIL", "FAILED"}
            completed_items = [
                r for r in results 
                if (r.get("ACTION_STATUS") or "").strip() in done_statuses
            ]
            current_count = len(completed_items)
            
            # 진행률 계산 (0으로 나누기 방지)
            percent = 0.0
            if target_count > 0:
                percent = round((current_count / target_count) * 100, 1)

            # 상태 계산: 모든 항목이 종료되면 실패 항목 유무에 따라 SUCCESS/FAIL 판정
            status = data.get("status") or data.get("STATUS") or "UNKNOWN"
            if target_count > 0 and current_count >= target_count:
                has_failed = any((r.get("ACTION_STATUS") or "").strip() in failed_statuses for r in results)
                status = "FAIL" if has_failed else "SUCCESS"

            # 응답 객체 생성
            return ActionStatusResponse(
                historyId=data.get("id") or history_id,
                status=status,
                serverName=data.get("server_name") or data.get("HOSTNAME") or "Unknown",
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

    def _load_index_records(self):
        index_path = settings.ACTION_INDEX_PATH
        if not index_path.exists():
            return []
        try:
            with open(index_path, "r", encoding="utf-8") as f:
                data = json.load(f)
            return data if isinstance(data, list) else []
        except Exception as e:
            print(f"Error reading action index: {e}")
            return []

    def get_index_record(self, history_id: str):
        records = self._load_index_records()
        return next((r for r in records if isinstance(r, dict) and r.get("id") == history_id), None)

    def get_recent_session(self, server_name: Optional[str] = None) -> Optional[ActionRecentSession]:
        records = self._load_index_records()
        if server_name:
            records = [r for r in records if isinstance(r, dict) and r.get("server_name") == server_name]
        else:
            records = [r for r in records if isinstance(r, dict)]

        if not records:
            return None

        records.sort(key=lambda x: x.get("timestamp", ""), reverse=True)
        record = records[0]
        history_id = str(record.get("id", "")).strip()
        if not history_id:
            return None

        status_data = self.get_status(history_id)
        results = status_data.results if status_data else []

        done_statuses = {"조치완료", "조치불필요", "조치실패", "롤백완료", "DRY-RUN", "SUCCESS", "FAIL", "FAILED"}
        success_statuses = {"조치완료", "조치불필요", "DRY-RUN", "SUCCESS"}
        failed_statuses = {"조치실패", "FAIL", "FAILED"}
        rollback_statuses = {"롤백완료"}

        completed_count = (
            status_data.progress.current if status_data
            else sum(1 for r in results if (r.get("ACTION_STATUS") or "").strip() in done_statuses)
        )
        target_count = (
            status_data.progress.total if status_data
            else int((record.get("summary") or {}).get("total", len(results)) or 0)
        )

        success_count = sum(1 for r in results if (r.get("ACTION_STATUS") or "").strip() in success_statuses)
        failed_count = sum(1 for r in results if (r.get("ACTION_STATUS") or "").strip() in failed_statuses)
        rollback_count = sum(1 for r in results if (r.get("ACTION_STATUS") or "").strip() in rollback_statuses)

        requested_codes = record.get("requested_codes") or []
        if not requested_codes:
            requested_codes = [r.get("CHECK_CODE") for r in results if r.get("CHECK_CODE")]

        backup_dir = Path("/tmp/autoever_action_backup") / history_id
        backup_has_files = backup_dir.exists() and backup_dir.is_dir() and any(backup_dir.iterdir())
        changed_codes = [
            str(r.get("CHECK_CODE") or "").strip()
            for r in results
            if str(r.get("ACTION_STATUS") or "").strip() == "조치완료" and str(r.get("CHECK_CODE") or "").strip()
        ]
        rollback_target_codes = changed_codes if changed_codes else ([] if results else requested_codes)
        missing_backup_codes = []
        if backup_dir.exists() and backup_dir.is_dir():
            for code in rollback_target_codes:
                req_files = self.rollback_backup_requirements.get(code, [])
                if req_files and any(not (backup_dir / f).exists() for f in req_files):
                    missing_backup_codes.append(code)

        session_status = (status_data.status if status_data else str(record.get("status", "UNKNOWN"))).upper()
        rollback_ready = bool(backup_has_files) and session_status != "RUNNING" and not missing_backup_codes and bool(rollback_target_codes)
        if session_status == "RUNNING":
            rollback_reason = "진행중인 조치 세션은 롤백할 수 없습니다."
        elif not backup_dir.exists():
            rollback_reason = "백업 디렉토리가 존재하지 않습니다."
        elif not backup_has_files:
            rollback_reason = "백업 파일이 남아있지 않습니다."
        elif missing_backup_codes:
            rollback_reason = f"롤백 필수 백업 누락: {', '.join(missing_backup_codes)}"
        elif not rollback_target_codes:
            rollback_reason = "롤백 대상 항목이 없습니다."
        else:
            rollback_reason = ""

        return ActionRecentSession(
            historyId=history_id,
            serverName=record.get("server_name", "Unknown"),
            startedAt=record.get("timestamp", ""),
            durationSec=int(record.get("duration", 0) or 0),
            status=(status_data.status if status_data else str(record.get("status", "UNKNOWN"))),
            targetCount=int(target_count),
            completedCount=int(completed_count),
            successCount=int(success_count),
            failedCount=int(failed_count),
            rollbackCount=int(rollback_count),
            requestedCodes=requested_codes,
            rollbackReady=rollback_ready,
            rollbackReason=rollback_reason,
        )
