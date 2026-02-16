from typing import Any, List, Optional

from fastapi import APIRouter, BackgroundTasks, Depends, HTTPException, Query
from pydantic import BaseModel, Field

from core.auth import get_current_user
from models.schemas import (
    AnsibleResultPayload,
    ActionRequest,
    AnsibleScriptPayload,
    AnsibleTaskResult,
    JobType,
    ActionStatusResponse,
    ActionRecentSession,
    ActionRollbackRequest,
    ActionRollbackResponse,
)
from services.ansible.runner import (
    run_scan,
    run_action,
    get_server_list,
    get_server_inventory,
)
from services.data.history_repo import HistoryRepository
from services.data.action_repo import ActionRepository

router = APIRouter(
    prefix="/api/v1",
    tags=["diagnostics"],
)

history_repo = HistoryRepository()
action_repo = ActionRepository()

class ScanRunRequest(BaseModel):
    server_name: Optional[str] = Field(default=None, alias="serverName")
    target_codes: Optional[List[str]] = Field(default=None, alias="targetCodes")
    recheck_context: Optional[str] = Field(default=None, alias="recheckContext")
    execution_mode: Optional[str] = Field(default=None, alias="executionMode")

    class Config:
        populate_by_name = True

# --------------------------------------------------
# 1. 실행 (Trigger) API
# --------------------------------------------------
@router.post("/diagnostics/run", dependencies=[Depends(get_current_user)])
def run_one_scan(
    req: Optional[ScanRunRequest] = None,
    server_name: Optional[str] = Query(default=None),
    execution_mode: Optional[str] = Query(default=None),
):
    """
    특정 서버에 대해 Ansible 진단 실행
    """
    resolved_server_name = (
        (req.server_name if req else None)
        or server_name
    )
    if not resolved_server_name:
        raise HTTPException(status_code=422, detail="serverName or server_name is required")

    servers = get_server_list()
    if resolved_server_name not in servers:
        raise HTTPException(
            status_code=404,
            detail=f"서버 '{resolved_server_name}'을(를) 찾을 수 없습니다.\n대상 서버: {servers}"
        )

    requested_codes = [c for c in (req.target_codes if req and req.target_codes else []) if c]
    recheck_context = (req.recheck_context if req else None) or ""
    recheck_context = recheck_context.strip().lower()
    if recheck_context not in {"post_action", "post_rollback"}:
        recheck_context = None

    req_execution_mode = (req.execution_mode if req else None)
    resolved_execution_mode = (req_execution_mode or execution_mode or "").strip().lower()
    if resolved_execution_mode not in {"normal", "availability"}:
        resolved_execution_mode = "normal"

    history_id = run_scan(
        resolved_server_name,
        requested_codes or None,
        scan_context=recheck_context,
        execution_mode=resolved_execution_mode,
    )

    return {
        "status": "started",
        "historyId": history_id,
        "serverName": resolved_server_name
    }


@router.post("/diagnostics/run/all", dependencies=[Depends(get_current_user)])
def run_all_diagnostics(execution_mode: Optional[str] = Query(default=None)):
    """
    모든 서버에 대해 진단 실행
    """
    servers = get_server_list()

    resolved_execution_mode = (execution_mode or "").strip().lower()
    if resolved_execution_mode not in {"normal", "availability"}:
        resolved_execution_mode = "normal"

    tasks = []
    for server in servers:
        history_id = run_scan(server, execution_mode=resolved_execution_mode)
        tasks.append(history_id)

    return {
        "status": "started",
        "message": "모든 서버에 대한 진단을 시작했습니다.",
        "target_count": len(servers),
        "targets": servers,
        "history_ids": tasks
    }


@router.get("/servers", dependencies=[Depends(get_current_user)])
def get_servers():
    """
    인벤토리 기준 서버 목록(이름/IP/OS) 반환
    """
    return get_server_inventory()


@router.post("/action/run", dependencies=[Depends(get_current_user)])
def run_one_action(
    server_name: str,
    req: ActionRequest,
    execution_mode: Optional[str] = Query(default=None),
):
    """
    특정 서버에 대해 Ansible 조치 실행
    """
    servers = get_server_list()
    if server_name not in servers:
        raise HTTPException(
            status_code=404,
            detail=f"서버 '{server_name}'을(를) 찾을 수 없습니다.\n대상 서버: {servers}"
        )

    resolved_execution_mode = (execution_mode or "").strip().lower()
    if resolved_execution_mode not in {"normal", "availability"}:
        resolved_execution_mode = "normal"

    history_id = run_action(server_name, req.target_codes, execution_mode=resolved_execution_mode)

    return {
        "status": "started",
        "historyId": history_id,
        "serverName": server_name
    }

# --------------------------------------------------
# 2. Ansible 결과 수신 API (Callback)
# --------------------------------------------------
@router.post("/scan/check_result/{history_id}")
def receive_scan_result(history_id: str, payload: AnsibleResultPayload):
    """
    [진단 결과 수신] Ansible check.yml 종료(SUCCESS, FAIL) 시 호출
    """
    full_result_data = payload.model_dump(by_alias=True)

    history_repo.update_status(
        history_id=history_id,
        job_type=JobType.SCAN,
        status=payload.status,
        result_data=full_result_data  # 전체 데이터를 통째로 넘김
    )

    return {"status": "ok", "received_id": history_id}

@router.post("/action/check_result/{history_id}")
def receive_action_result(history_id: str, payload: dict[str, Any]):
    """
    [진단 결과 수신] Ansible action.yml 종료(SUCCESS, FAIL) 시 호출
    """
    status = str(payload.get("STATUS") or payload.get("status") or "UNKNOWN").strip().upper()
    hostname = str(payload.get("HOSTNAME") or payload.get("hostname") or "Unknown")
    os_type = str(payload.get("OS_TYPE") or payload.get("os_type") or "Unknown")
    os_version = str(payload.get("OS_VERSION") or payload.get("os_version") or "Unknown")
    timestamp = str(payload.get("TIMESTAMP") or payload.get("timestamp") or "")

    raw_results = payload.get("RESULTS") or payload.get("results") or []
    normalized_results = []
    if isinstance(raw_results, list):
        for item in raw_results:
            if not isinstance(item, dict):
                continue
            normalized_results.append({
                "CHECK_CODE": item.get("CHECK_CODE"),
                "ACTION_STATUS": item.get("ACTION_STATUS") or item.get("STATUS") or "",
                "CURRENT_STATE": item.get("CURRENT_STATE") or item.get("ACTION_DETAIL") or "",
                "TIMESTAMP": item.get("TIMESTAMP") or timestamp,
            })

    full_result_data = {
        "STATUS": status,
        "HOSTNAME": hostname,
        "OS_TYPE": os_type,
        "OS_VERSION": os_version,
        "TIMESTAMP": timestamp,
        "CHECK_COUNT": int(payload.get("CHECK_COUNT") or payload.get("ACTION_COUNT") or len(normalized_results)),
        "RESULTS": normalized_results,
    }

    history_repo.update_status(
        history_id=history_id,
        job_type=JobType.ACTION,
        status=status,
        result_data=full_result_data
    )

    return {"status": "ok", "received_id": history_id}

@router.post("/action/check_result/{history_id}/{code}")
def receive_action_task_result(history_id: str, code: str, payload: AnsibleTaskResult):
    """
    [조치 Task 수신] Ansible이 Action 하나 끝낼 때마다 호출
    예: /action/check_result/H-1234/U-01
    """
    print(f"🔄 [Task] Action update: {history_id} -> {code} ({payload.status})")

    # 1. Payload를 딕셔너리로 변환 (대문자 키 유지)
    item_data = payload.model_dump(by_alias=True)

    # 2. 레포지토리의 '부분 업데이트' 함수 호출
    history_repo.update_single_item_status(
        history_id=history_id,
        job_type=JobType.ACTION,
        code=code,
        item_status=payload.status,
        item_result=item_data
    )

    return {"status": "ok", "updated_code": code}

#--------------------------------------------------
# 3. FE용 polling API
#--------------------------------------------------
@router.get("/scan/status/{history_id}", dependencies=[Depends(get_current_user)])
async def get_scan_status(history_id: str):
    """
    특정 점검 이력의 상태 조회 (FE용 Polling API)
    """
    record = history_repo.get_status_only(history_id)
    if not record:
        raise HTTPException(
            status_code=404,
            detail=f"History ID '{history_id}' not found."
        )

    return {
        "historyId": history_id,
        "status": record["status"]
    }

@router.get(
    "/action/status/{history_id}",
    response_model=ActionStatusResponse,
    dependencies=[Depends(get_current_user)],
)
async def get_action_status(history_id: str):
    """
    [Polling] 특정 조치 이력(history_id)의 실시간 진행 상태 조회
    """
    status_data = action_repo.get_status(history_id)

    if not status_data:
        raise HTTPException(status_code=404, detail="Action history not found")

    return status_data


@router.get(
    "/action/recent",
    response_model=Optional[ActionRecentSession],
    dependencies=[Depends(get_current_user)],
)
def get_recent_action_session(server_name: Optional[str] = Query(default=None)):
    """
    서버별 최근 조치 세션 요약 반환
    """
    return action_repo.get_recent_session(server_name=server_name)


@router.post(
    "/action/rollback/run",
    response_model=ActionRollbackResponse,
    dependencies=[Depends(get_current_user)],
)
def run_action_rollback(req: ActionRollbackRequest):
    """
    수동 롤백 실행 API
    """
    action_history_id = (req.action_history_id or "").strip()
    if not action_history_id:
        raise HTTPException(status_code=422, detail="actionHistoryId is required")

    record = action_repo.get_index_record(action_history_id)
    if not record:
        raise HTTPException(status_code=404, detail="Action history not found")

    status_data = action_repo.get_status(action_history_id)
    if not status_data:
        raise HTTPException(status_code=404, detail="Action result file not found")

    if str(status_data.status).upper() == "RUNNING":
        raise HTTPException(status_code=409, detail="진행중인 조치 세션은 롤백할 수 없습니다.")

    action_execution_mode = str(record.get("execution_mode") or "normal").strip().lower()
    if action_execution_mode not in {"normal", "availability"}:
        action_execution_mode = "normal"
    if action_execution_mode == "availability":
        raise HTTPException(status_code=422, detail="가용성 모드 조치 이력은 현재 롤백을 지원하지 않습니다.")

    server_name = req.server_name or record.get("server_name") or status_data.serverName
    if not server_name:
        raise HTTPException(status_code=422, detail="serverName could not be resolved")
    servers = get_server_list()
    if server_name not in servers:
        raise HTTPException(
            status_code=404,
            detail=f"서버 '{server_name}'을(를) 찾을 수 없습니다.\n대상 서버: {servers}"
        )

    requested_codes = [str(c).strip() for c in (record.get("requested_codes") or []) if str(c).strip()]
    changed_codes = [
        str(r.get("CHECK_CODE") or "").strip()
        for r in (status_data.results or [])
        if isinstance(r, dict)
        and str(r.get("ACTION_STATUS") or "").strip() == "조치완료"
        and str(r.get("CHECK_CODE") or "").strip()
    ]
    changed_codes_dedup = list(dict.fromkeys(changed_codes))
    changed_set = set(changed_codes_dedup)

    if requested_codes:
        rollback_codes = [c for c in requested_codes if c in changed_set]
        if rollback_codes:
            rollback_set = set(rollback_codes)
            rollback_codes += [c for c in changed_codes_dedup if c not in rollback_set]
    else:
        rollback_codes = changed_codes_dedup

    if not rollback_codes:
        raise HTTPException(status_code=422, detail="롤백 대상 코드가 없습니다. (조치완료 항목 없음)")

    rollback_history_id = run_action(
        server_name=server_name,
        action_codes=rollback_codes,
        mode="rollback",
        rollback_history_id=action_history_id,
        execution_mode=action_execution_mode,
    )

    return ActionRollbackResponse(
        status="started",
        actionHistoryId=action_history_id,
        rollbackHistoryId=rollback_history_id,
        serverName=server_name,
        message="수동 롤백을 시작했습니다.",
    )
