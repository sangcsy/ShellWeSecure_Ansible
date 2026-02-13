// components/modals/RemediationModal.tsx
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "./ui/dialog";
import { Button } from "./ui/button";
import { Eye, Loader2 } from "lucide-react";
import { useEffect, useMemo, useState, useCallback, useRef } from "react";
import { Checkbox } from "./ui/checkbox";
import { getDashboardTheme } from "./ui/dashboard-theme";
import {
  AlertDialog,
  AlertDialogContent,
  AlertDialogDescription,
  AlertDialogFooter,
  AlertDialogHeader,
  AlertDialogTitle,
} from "./ui/alert-dialog";


export type RemediationState = "idle" | "running" | "success" | "failed";

type Severity = "critical" | "high" | "medium" | "low";
type Status = "양호" | "취약" | "수동 확인 필요" | "점검 불가";

type Vulnerability = {
  id: string;
  code: string;
  title: string;
  severity: Severity;
  category: string;
  status: Status;
  discoveredDate: string; // "YYYY-MM-DD" or ISO
  description: string;
  currentState: string;
  recommendedState: string;
  operationalMeaning: string;
  inspectionCode: string;
};

type Props = {
  open: boolean;
  onOpenChange: (v: boolean) => void;
  isDarkMode: boolean;

  serverName: string; // ✅ 추가 (조치 실행할 서버)

  items: Vulnerability[];
  stateByCode: Record<string, RemediationState>;
  errorByCode: Record<string, string | undefined>;
  bulkRunning: boolean;

  onRemediateSelected: (codes: string[]) => Promise<void> | void;
  onOpenDetail: (code: string) => void;
};


function severityUi(sev: Severity) {
  switch (sev) {
    case "critical":
      return { label: "치명", dot: "text-red-500" };
    case "high":
      return { label: "높음", dot: "text-orange-500" };
    case "medium":
      return { label: "중간", dot: "text-yellow-400" };
    case "low":
      return { label: "낮음", dot: "text-zinc-400" };
  }
}

function statusUi(st: Status) {
  switch (st) {
    case "취약":
      return { text: "[취약]", cls: "text-red-500" };
    case "양호":
      return { text: "[양호]", cls: "text-green-500" };
    case "수동 확인 필요":
      return { text: "[수동]", cls: "text-yellow-400" };
    case "점검 불가":
      return { text: "[불가]", cls: "text-zinc-400" };
  }
}

function runStateUi(s: RemediationState) {
  switch (s) {
    case "idle":
      return { label: "대기", cls: "text-zinc-400" };
    case "running":
      return { label: "진행중", cls: "text-yellow-400" };
    case "success":
      return { label: "성공", cls: "text-green-500" };
    case "failed":
      return { label: "실패", cls: "text-red-500" };
  }
}

function fmtDate(d: string) {
  if (!d) return "-";
  // ISO도 들어올 수 있으니 앞 10자리만
  const s = d.includes("T") ? d.split("T")[0] : d;
  return s;
}

export function RemediationModal({
  open,
  onOpenChange,
  isDarkMode,
  items,
  stateByCode,
  serverName,
  errorByCode,
  bulkRunning,
  onRemediateSelected,
  onOpenDetail,
}: Props) {
  const theme = getDashboardTheme(isDarkMode);
  const { cardBg, borderColor, textPrimary, textSecondary, hoverBg, tableHeadBg } = theme;
  const modalBg = cardBg;
  const border = borderColor;
  const text = textPrimary;
  const sub = textSecondary;
  const hover = hoverBg;

    // ✅ 체크 상태
  const [selected, setSelected] = useState<Record<string, boolean>>({});
  const [selectRunning, setSelectRunning] = useState(false);
  const [confirmOpen, setConfirmOpen] = useState(false);
  const [confirmQueue, setConfirmQueue] = useState<string[]>([]);
  const [confirmIndex, setConfirmIndex] = useState(0);
  const approvedCodesRef = useRef<string[]>([]);

  // 모달 열릴 때/목록 바뀔 때 선택 초기화
  useEffect(() => {
    if (!open) return;
    const next: Record<string, boolean> = {};
    for (const v of items) next[v.code] = false;
    setSelected(next);
  }, [open]); // ✅ items 제거




  const selectedCodes = useMemo(
    () => Object.entries(selected).filter(([, v]) => v).map(([k]) => k),
    [selected]
  );
  const excludedGoodCount = useMemo(
    () => items.filter((v) => v.status === "양호").length,
    [items]
  );
  const actionableCount = useMemo(
    () => items.length - excludedGoodCount,
    [items.length, excludedGoodCount]
  );

  const allChecked = useMemo(() => {
    const selectable = items.filter((v) => v.status !== "양호");
    if (selectable.length === 0) return false;
    return selectable.every((v) => selected[v.code]);
  }, [items, selected]);

  const someChecked = useMemo(() => {
    return selectedCodes.length > 0 && !allChecked;
  }, [selectedCodes, allChecked]);

  const toggleAll = useCallback(() => {
    const next: Record<string, boolean> = {};
    const willCheck = !allChecked;
    for (const v of items) {
      next[v.code] = v.status !== "양호" ? willCheck : false;
    }
    setSelected(next);
  }, [items, allChecked]);

  const toggleOne = useCallback((code: string) => {
    setSelected((prev) => ({ ...prev, [code]: !prev[code] }));
  }, []);

  const currentConfirmCode = useMemo(
    () => confirmQueue[confirmIndex] ?? "",
    [confirmQueue, confirmIndex]
  );
  const currentConfirmItem = useMemo(
    () => items.find((v) => v.code === currentConfirmCode) ?? null,
    [items, currentConfirmCode]
  );

  const closeConfirmFlow = useCallback(() => {
    setConfirmOpen(false);
    setConfirmQueue([]);
    setConfirmIndex(0);
  }, []);

  const runApprovedCodes = useCallback(async (codes: string[]) => {
    if (codes.length === 0) return;
    try {
      setSelectRunning(true);
      await Promise.resolve(onRemediateSelected(codes));
    } finally {
      setSelectRunning(false);
    }
  }, [onRemediateSelected]);

  const advanceConfirm = useCallback((approvedCodes: string[]) => {
    if (confirmIndex + 1 < confirmQueue.length) {
      setConfirmIndex((idx) => idx + 1);
      return;
    }
    closeConfirmFlow();
    runApprovedCodes(approvedCodes);
  }, [confirmIndex, confirmQueue.length, closeConfirmFlow, runApprovedCodes]);

  // ✅ 선택된 것만 조치(순차 실행)
  const remediateSelected = useCallback(async () => {
    if (selectedCodes.length === 0) return;
    const queue = selectedCodes.filter((code) => {
      const item = items.find((v) => v.code === code);
      return item && item.status !== "양호";
    });
    if (queue.length === 0) return;

    approvedCodesRef.current = [];
    setConfirmQueue(queue);
    setConfirmIndex(0);
    setConfirmOpen(true);
  }, [selectedCodes, items]);

  const handleConfirmYes = useCallback(() => {
    if (!currentConfirmCode) return;
    approvedCodesRef.current = [...approvedCodesRef.current, currentConfirmCode];
    advanceConfirm(approvedCodesRef.current);
  }, [currentConfirmCode, advanceConfirm]);

  const handleConfirmNo = useCallback(() => {
    advanceConfirm(approvedCodesRef.current);
  }, [advanceConfirm]);

  const headerDisabled = bulkRunning || selectRunning;
  const actionDisabled = headerDisabled || selectedCodes.length === 0;


  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      {/* ✅ padding/여백 줄이고, 스샷처럼 “박스 하나”로 보이게 */}
      <DialogContent
        className={[
            "w-[95vw] max-w-[95vw] sm:max-w-[95vw] md:max-w-[95vw] lg:max-w-[95vw] xl:max-w-[95vw]",
            "p-0 font-mono",
            modalBg,
            "border",
            border,
            "shadow-2xl",
        ].join(" ")}
        >

        <DialogHeader className={`px-4 py-3 border-b ${border}`}>
          <div className="flex items-center justify-between gap-3">
            <DialogTitle className={`text-sm ${text}`}>조치하기</DialogTitle>

            <div className="flex items-center gap-2">
            <Button
                onClick={toggleAll}
                disabled={headerDisabled || items.length === 0}
                className={[
                    "h-8 px-3 text-xs rounded border transition-colors",
                    allChecked
                    ? (
                        isDarkMode
                          ? "border-red-800/60 bg-red-500/15 text-red-200 hover:bg-red-500/25"
                          : "border-red-300 bg-red-50 text-red-700 hover:bg-red-100"
                      )
                    : (
                        isDarkMode
                          ? "border-green-800/60 bg-green-500/15 text-green-200 hover:bg-green-500/25"
                          : "border-green-300 bg-green-50 text-green-700 hover:bg-green-100"
                      ),
                    "disabled:opacity-40 disabled:cursor-not-allowed",
                ].join(" ")}
                >
                {allChecked ? "모두 해제" : "모두 선택"}
            </Button>



            <Button
                onClick={remediateSelected}
                disabled={actionDisabled}
                className={`
                    h-8 px-3 rounded border text-xs
                    border-orange-900/50
                    bg-orange-500/10 text-orange-500
                    hover:bg-orange-500/20
                    transition-colors
                    flex items-center gap-2
                    disabled:opacity-40 disabled:cursor-not-allowed
                `}
                >
                {(selectRunning || bulkRunning) ? (
                    <Loader2 className="size-4 animate-spin" />
                ) : (
                    <Eye className="size-4" />   
                )}
                선택 조치하기 ({selectedCodes.length})
            </Button>

            </div>

          </div>

          <div className={`text-[11px] ${sub} mt-1`}>
            대상 {items.length}개 / 조치 가능 {actionableCount}개 / 양호 제외 {excludedGoodCount}개
          </div>
        </DialogHeader>

        <div className="max-h-[60vh] overflow-auto">
          <table className={`w-full text-[12px] ${text}`}>
	            <thead className={`sticky top-0 z-10 ${tableHeadBg}`}>
              <tr className={`border-b ${border} ${sub}`}>


                <th className="py-3 px-2 w-[44px]">
                    <div className="flex items-center justify-center">
                        <Checkbox
                        checked={allChecked}
                        onCheckedChange={toggleAll}
                        disabled={headerDisabled || items.length === 0}
                        />
                    </div>
                </th>





                <th className="text-left py-3 px-4 font-normal w-[90px] whitespace-nowrap">코드</th>
                <th className="text-left py-3 px-4 font-normal">검사항목</th>
                <th className="text-left py-3 px-4 font-normal w-[120px]">카테고리</th>
                <th className="text-left py-3 px-4 font-normal w-[90px]">상태</th>
                <th className="text-left py-3 px-4 font-normal w-[90px] whitespace-nowrap">심각도</th>
                <th className="text-left py-3 px-4 font-normal w-[110px]">날짜</th>
                <th className="text-left py-3 px-4 font-normal w-[170px]"></th>
              </tr>
            </thead>

            <tbody>
              {items.map((v) => {
                const runState = stateByCode[v.code] ?? stateByCode[v.code.toUpperCase()] ?? "idle";
                const runUi = runStateUi(runState);
                const stUi = statusUi(v.status);
                const sevUi = severityUi(v.severity);
                const err = errorByCode[v.code];

                const running = bulkRunning || runState === "running";
                const selectable = v.status !== "양호";

                return (
                  <tr key={v.id} className={`border-b ${border} ${hover} transition-colors`}>
                    
                    {/* ✅ NEW: 행 체크박스 컬럼 */}
                    <td className="py-3 px-2 align-top">
                    <div
                        className="flex items-start justify-center pt-1"
                        onClick={(e) => e.stopPropagation()} // ✅ row 클릭 먹는 거 방지
                    >
                        <Checkbox
                        checked={!!selected[v.code]}
                        onCheckedChange={() => toggleOne(v.code)}
                        disabled={headerDisabled || running || !selectable}
                        />
                    </div>
                    </td>
                                
                    
                    
                    
                    
                    {/* 코드 */}
                    <td className="py-3 px-4 align-top text-orange-500 whitespace-nowrap">
                      {v.code}
                    </td>

                    {/* 검사항목 (제목 + 설명) */}
                    <td className="py-3 px-4 align-top">
                      <div className="leading-5">{v.title}</div>
                      <div className={`text-[11px] ${sub} leading-4 mt-1`}>
                        {v.description}
                      </div>
                      {err ? (
                        <div className="text-[11px] text-red-500 mt-1">에러: {err}</div>
                      ) : null}
                    </td>

                    {/* 카테고리 */}
                    <td className={`py-3 px-4 align-top ${sub}`}>
                      {v.category || "-"}
                    </td>

                    {/* 상태: 스샷처럼 [취약] */}
                    <td className="py-3 px-4 align-top">
                      <span className={stUi.cls}>{stUi.text}</span>
                    </td>

                    {/* 심각도: 점 + 라벨 */}
                    <td className="py-3 px-4 align-top whitespace-nowrap">
                      <div className="inline-flex items-center gap-2 whitespace-nowrap">
                        <span className={`${sevUi.dot}`}>●</span>
                        <span className={sub}>{sevUi.label}</span>
                      </div>
                      {/* (선택) 실행상태도 같은 셀에 작게 */}
                      <div className={`text-[10px] mt-1 ${runUi.cls}`}>
                        ● {runUi.label}
                      </div>
                      {!selectable && (
                        <div className="text-[10px] text-green-500 mt-1">
                          양호 상태는 조치 제외
                        </div>
                      )}
                    </td>

                    {/* 날짜 */}
                    <td className={`py-3 px-4 align-top ${sub}`}>
                      {fmtDate(v.discoveredDate)}
                    </td>

                    {/* 버튼들: 스샷처럼 오른쪽 작은 버튼 */}
                    <td className="py-3 px-4 align-top">
                      <div className="flex items-center justify-end gap-2">
                        <Button
                            onClick={() => onOpenDetail(v.code)}
                            disabled={bulkRunning}
                            className={[
                                "h-8 px-3 text-[11px] rounded border transition-colors flex items-center gap-2",
                                isDarkMode
                                ? "border-cyan-800/60 bg-cyan-500/10 text-cyan-300 hover:bg-cyan-500/20"
                                : "border-cyan-300 bg-cyan-50 text-cyan-700 hover:bg-cyan-100",
                                "disabled:opacity-40 disabled:cursor-not-allowed",
                            ].join(" ")}
                            >
                            <Eye className="size-4" />
                            상세
                        </Button>


                        
                      </div>
                    </td>
                  </tr>
                );
              })}

              {items.length === 0 && (
                <tr>
                  <td colSpan={8} className={`py-10 text-center text-xs ${sub}`}>
                    조치할 취약 항목이 없습니다.
                  </td>
                </tr>
              )}

            </tbody>
          </table>
        </div>
      </DialogContent>

      <AlertDialog
        open={confirmOpen}
        onOpenChange={(v) => {
          if (!v) closeConfirmFlow();
        }}
      >
        <AlertDialogContent className={`${modalBg} ${border} ${text}`}>
          <AlertDialogHeader>
            <AlertDialogTitle>
              정말 조치하시겠습니까?
            </AlertDialogTitle>
            <AlertDialogDescription>
              {confirmQueue.length > 0
                ? `(${confirmIndex + 1}/${confirmQueue.length}) ${currentConfirmCode}`
                : ""}
            </AlertDialogDescription>
          </AlertDialogHeader>

          {currentConfirmItem && (
            <div className="space-y-2 text-sm">
              <div>
                <span className="text-orange-500 mr-2">{currentConfirmItem.code}</span>
                <span>{currentConfirmItem.title}</span>
              </div>
              <div className={`text-xs ${sub}`}>현재 상태</div>
              <div className="text-xs rounded border p-2">{currentConfirmItem.currentState}</div>
              <div className={`text-xs ${sub}`}>조치 후 기대 상태</div>
              <div className="text-xs rounded border p-2 text-green-500">{currentConfirmItem.recommendedState}</div>
              <div className={`text-xs ${sub}`}>점검/변경 관련 명령</div>
              <div className="text-xs rounded border p-2 font-mono">{currentConfirmItem.inspectionCode || "-"}</div>
              <div className={`text-xs ${sub}`}>예상 영향</div>
              <div className="text-xs rounded border p-2">{currentConfirmItem.operationalMeaning || "-"}</div>
            </div>
          )}

          <AlertDialogFooter>
            <Button
              type="button"
              variant="outline"
              onClick={handleConfirmNo}
            >
              No
            </Button>
            <Button
              type="button"
              onClick={handleConfirmYes}
            >
              Yes
            </Button>
          </AlertDialogFooter>
        </AlertDialogContent>
      </AlertDialog>
    </Dialog>
  );
}
