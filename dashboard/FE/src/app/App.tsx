// app/App.tsx
import { Routes, Route, Navigate } from "react-router-dom";
import { ScanHomePage } from "./components/ScanHomePage";
import { SecurityDashboard } from "./components/SecurityDashboard";

export default function App() {
  return (
    <Routes>
      <Route path="/" element={<ScanHomePage />} />
      <Route path="/dashboard/report/:historyId" element={<SecurityDashboard />} />

      {/* 없는 경로는 홈으로 */}
      <Route path="*" element={<Navigate to="/" replace />} />
    </Routes>
  );
}
