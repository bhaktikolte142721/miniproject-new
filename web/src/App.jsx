import { BrowserRouter, Navigate, Route, Routes } from 'react-router-dom';
import { AlarmPreferencesModal } from './components/alarms/AlarmPreferencesModal.jsx';
import { GlobalAlarmOverlay } from './components/alarms/GlobalAlarmOverlay.jsx';
import { ProtectedRoute, PublicOnlyRoute } from './components/RouteGuards.jsx';
import { DevSimulationDrawer } from './components/simulation/DevSimulationDrawer.jsx';
import { AlarmProvider } from './hooks/useAlarms.jsx';
import { AuthProvider } from './hooks/useAuth.jsx';
import { DevSimulationProvider } from './hooks/useDevSimulation.jsx';
import { AlertsPage } from './pages/AlertsPage.jsx';
import { DashboardPage } from './pages/DashboardPage.jsx';
import { LandingPage } from './pages/LandingPage.jsx';
import { LoginPage } from './pages/LoginPage.jsx';
import { NurseActivityPage } from './pages/NurseActivityPage.jsx';
import { PatientDetailPage } from './pages/PatientDetailPage.jsx';
import { PatientHistoryPage } from './pages/PatientHistoryPage.jsx';
import { PatientsBedsPage } from './pages/PatientsBedsPage.jsx';

export function App() {
  const routesAndAlarmShell = (
    <>
      <Routes>
        <Route path="/" element={<LandingPage />} />
        <Route
          path="/login"
          element={
            <PublicOnlyRoute>
              <LoginPage />
            </PublicOnlyRoute>
          }
        />
        <Route
          path="/app"
          element={
            <ProtectedRoute>
              <DashboardPage />
            </ProtectedRoute>
          }
        />
        <Route
          path="/patients"
          element={
            <ProtectedRoute>
              <PatientsBedsPage />
            </ProtectedRoute>
          }
        />
        <Route
          path="/patients/:id"
          element={
            <ProtectedRoute>
              <PatientDetailPage />
            </ProtectedRoute>
          }
        />
        <Route
          path="/alerts"
          element={
            <ProtectedRoute>
              <AlertsPage />
            </ProtectedRoute>
          }
        />
        <Route
          path="/history"
          element={
            <ProtectedRoute>
              <PatientHistoryPage />
            </ProtectedRoute>
          }
        />
        <Route
          path="/activity"
          element={
            <ProtectedRoute>
              <NurseActivityPage />
            </ProtectedRoute>
          }
        />
        <Route path="*" element={<Navigate to="/" replace />} />
      </Routes>
      <GlobalAlarmOverlay />
      <AlarmPreferencesModal />
      {import.meta.env.DEV ? <DevSimulationDrawer /> : null}
    </>
  );

  return (
    <BrowserRouter>
      <AuthProvider>
        <AlarmProvider>
          {import.meta.env.DEV ? (
            <DevSimulationProvider>{routesAndAlarmShell}</DevSimulationProvider>
          ) : (
            routesAndAlarmShell
          )}
        </AlarmProvider>
      </AuthProvider>
    </BrowserRouter>
  );
}

export default App;
