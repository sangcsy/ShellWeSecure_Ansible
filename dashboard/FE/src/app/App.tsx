// app/App.tsx
import { Routes, Route, Navigate } from "react-router-dom";
import ScanHomeContainer from "./components/ScanHomeContainer"; // ✅ 추가
import { SecurityDashboard } from "./components/SecurityDashboard";

export default function App() {
  return (
    <Routes>
      <Route path="/" element={<ScanHomeContainer />} /> {/* ✅ 여기 바꿈 */}
      <Route path="/dashboard/report/:historyId" element={<SecurityDashboard />} />

      {/* 없는 경로는 홈으로 */}
      <Route path="*" element={<Navigate to="/" replace />} />
    </Routes>
  );
}
