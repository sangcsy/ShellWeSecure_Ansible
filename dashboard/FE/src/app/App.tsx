// app/App.tsx
import { Routes, Route, Navigate } from "react-router-dom";
import type { ReactElement } from "react";
import ScanHomeContainer from "./components/ScanHomeContainer";
import { SecurityDashboard } from "./components/SecurityDashboard";
import { LoginPage } from "./components/LoginPage";
import { Toaster } from "./components/ui/sonner";
import { isAuthenticated } from "./components/lib/api-client";

function ProtectedRoute({ children }: { children: ReactElement }) {
  if (!isAuthenticated()) {
    return <Navigate to="/login" replace />;
  }
  return children;
}

export default function App() {
  return (
    <>
      <Routes>
        <Route path="/login" element={<LoginPage />} />
        <Route
          path="/"
          element={
            <ProtectedRoute>
              <ScanHomeContainer />
            </ProtectedRoute>
          }
        />
        <Route
          path="/dashboard/report/:historyId"
          element={
            <ProtectedRoute>
              <SecurityDashboard />
            </ProtectedRoute>
          }
        />

        {/* 없는 경로는 홈으로 */}
        <Route path="*" element={<Navigate to={isAuthenticated() ? "/" : "/login"} replace />} />
      </Routes>
      <Toaster />
    </>
  );
}
