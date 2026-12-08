import { useCallback, useEffect, useMemo, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { DashboardSidebar } from '../components/dashboard/DashboardSidebar.jsx';
import { DashboardTopbar } from '../components/dashboard/DashboardTopbar.jsx';
import { AddHardwareBedDialog } from '../components/patients/AddHardwareBedDialog.jsx';
import { PatientBedDetailsTable } from '../components/patients/PatientBedDetailsTable.jsx';
import { PatientsSummaryCards } from '../components/patients/PatientsSummaryCards.jsx';
import { WardBedOverviewGrid } from '../components/patients/WardBedOverviewGrid.jsx';
import { useAuth } from '../hooks/useAuth.jsx';
import { fetchClinicalThresholds } from '../services/authService.js';
import { connectWardRealtime } from '../services/realtimeClient.js';
import {
  fetchActiveAlerts,
  fetchActivePatients,
  fetchDevices,
} from '../services/wardService.js';
import { derivePatientDisplayStatus } from '../utils/wardStatus.js';

const BED_VIEW_PAGE_SIZE = 5;
const LIST_VIEW_PAGE_SIZE = 10;

export function PatientsBedsPage() {
  const { user, logout } = useAuth();
  const navigate = useNavigate();

  const [patients, setPatients] = useState([]);
  const [alerts, setAlerts] = useState([]);
  const [devices, setDevices] = useState([]);
  const [staleAfterSeconds, setStaleAfterSeconds] = useState(30);
  const [isLoading, setIsLoading] = useState(true);
  const [loadError, setLoadError] = useState('');

  const [viewMode, setViewMode] = useState('bed'); // 'bed' | 'list'
  const [selectedWard, setSelectedWard] = useState('all');
  const [searchQuery, setSearchQuery] = useState('');
  const [page, setPage] = useState(1);
  const [nowMs, setNowMs] = useState(() => Date.now());
  const [mobileMenuOpen, setMobileMenuOpen] = useState(false);
  const [navNotice, setNavNotice] = useState('');
  const [hardwareBedForm, setHardwareBedForm] = useState(null);

  const loadData = useCallback(async () => {
    setIsLoading(true);
    setLoadError('');
    try {
      const [thresholdsRes, patientsRes, alertsRes, devicesRes] = await Promise.all([
        fetchClinicalThresholds().catch(() => null),
        fetchActivePatients(200),
        fetchActiveAlerts(50),
        fetchDevices(200).catch(() => ({ devices: [] })),
      ]);

      const backendStale = thresholdsRes?.clinicalThresholds?.telemetry?.staleAfterSeconds;
      if (typeof backendStale === 'number' && backendStale > 0) {
        setStaleAfterSeconds(backendStale);
      }

      setPatients(patientsRes?.patients || []);
      setAlerts(alertsRes?.alerts || []);
      setDevices(devicesRes?.devices || []);
    } catch (err) {
      setLoadError(err.message || 'Unable to load patients and beds from the server.');
    } finally {
      setIsLoading(false);
    }
  }, []);

  useEffect(() => {
    loadData();
  }, [loadData]);

  useEffect(() => {
    if (!import.meta.env.DEV) return undefined;
    const handleWardSync = () => loadData();
    window.addEventListener('sentinel:ward-sync', handleWardSync);
    return () => window.removeEventListener('sentinel:ward-sync', handleWardSync);
  }, [loadData]);

  useEffect(() => {
    const timer = window.setInterval(() => {
      setNowMs(Date.now());
    }, 5000);
    return () => window.clearInterval(timer);
  }, []);

  useEffect(() => {
    return connectWardRealtime({
      onReconnect: () => loadData(),
      onEvent: (message) => {
        const { type, payload } = message || {};
        if (!type || !payload) return;

        if (type === 'vitals_update' && payload.vital) {
          const incoming = payload.vital;
          setPatients((prev) =>
            prev.map((p) =>
              p.id === incoming.patientId
                ? {
                    ...p,
                    latestVital: {
                      id: incoming.id,
                      heartRate: incoming.heartRate,
                      spo2: incoming.spo2,
                      telemetryStatus: incoming.telemetryStatus,
                      clinicalStatus: incoming.clinicalStatus,
                      recordedAt: incoming.recordedAt,
                    },
                  }
                : p
            )
          );
        } else if (type === 'critical_alarm' && payload.alert) {
          const incomingAlert = payload.alert;
          setAlerts((prev) => [
            incomingAlert,
            ...prev.filter((a) => a.id !== incomingAlert.id),
          ]);
        } else if (
          (type === 'alarm_acknowledged' || type === 'alarm_resolved') &&
          payload.alert
        ) {
          setAlerts((prev) => prev.filter((a) => a.id !== payload.alert.id));
        } else if (type === 'device_status' && payload.device) {
          const updatedDevice = payload.device;
          setDevices((prev) =>
            prev.map((d) => (d.id === updatedDevice.id ? updatedDevice : d))
          );
          setPatients((prev) =>
            prev.map((p) =>
              p.assignedDeviceId === updatedDevice.id
                ? {
                    ...p,
                    assignedDevice: {
                      id: updatedDevice.id,
                      deviceUid: updatedDevice.deviceUid,
                      deviceName: updatedDevice.deviceName,
                      deviceType: updatedDevice.deviceType,
                      status: updatedDevice.status,
                      lastSeenAt: updatedDevice.lastSeenAt,
                    },
                  }
                : p
            )
          );
        }
      },
    });
  }, [loadData]);

  const availableGateways = devices.filter(
    (device) => device.deviceType === 'esp32_gateway' &&
      !['maintenance', 'decommissioned'].includes(device.status)
  );

  function openHardwareBedForm() {
    setHardwareBedForm({
      gatewayId: availableGateways.length === 1 ? availableGateways[0].id : '',
      ward: selectedWard === 'all' ? '' : selectedWard,
    });
  }

  function handleHardwareBedAdded(patient) {
    setHardwareBedForm(null);
    setSelectedWard(patient.ward);
    setSearchQuery('');
    setViewMode('bed');
    setPage(1);
    setNavNotice('Bed ' + patient.bedNumber + ' registered.');
    loadData();
  }

  const wards = useMemo(() => {
    return Array.from(new Set(patients.map((p) => p.ward).filter(Boolean))).sort((a, b) =>
      a.localeCompare(b)
    );
  }, [patients]);

  const alertsByPatientId = useMemo(() => {
    const map = new Map();
    for (const a of alerts) {
      const list = map.get(a.patientId) || [];
      list.push(a);
      map.set(a.patientId, list);
    }
    return map;
  }, [alerts]);

  const wardPatientsWithStatus = useMemo(() => {
    const inWard =
      selectedWard === 'all'
        ? patients
        : patients.filter((p) => p.ward === selectedWard);

    return inWard
      .map((patient) => {
        const pAlerts = alertsByPatientId.get(patient.id) || [];
        const displayStatus = derivePatientDisplayStatus(
          patient,
          pAlerts,
          staleAfterSeconds,
          nowMs
        );
        return { patient, displayStatus };
      })
      .sort((a, b) => {
        const bedA = a.patient.bedNumber || 'ZZZ';
        const bedB = b.patient.bedNumber || 'ZZZ';
        return bedA.localeCompare(bedB, undefined, { numeric: true });
      });
  }, [patients, selectedWard, alertsByPatientId, staleAfterSeconds, nowMs]);

  const filteredRows = useMemo(() => {
    const query = searchQuery.trim().toLowerCase();
    if (!query) return wardPatientsWithStatus;
    return wardPatientsWithStatus.filter(({ patient }) => {
      const name = (patient.fullName || '').toLowerCase();
      const code = (patient.patientCode || '').toLowerCase();
      const bed = (patient.bedNumber || '').toLowerCase();
      const bedPrefixed = patient.bedNumber ? `bed ${patient.bedNumber}`.toLowerCase() : '';
      return (
        name.includes(query) ||
        code.includes(query) ||
        bed.includes(query) ||
        bedPrefixed.includes(query)
      );
    });
  }, [wardPatientsWithStatus, searchQuery]);

  const summaryCounts = useMemo(() => {
    const occupied = wardPatientsWithStatus.filter(({ patient }) => Boolean(patient.bedNumber)).length;
    const unassignedNodes =
      selectedWard === 'all'
        ? devices.filter(
            (d) =>
              d.deviceType === 'pro_mini_node' &&
              d.status !== 'decommissioned' &&
              !d.assignedPatient
          ).length
        : 0;
    const totalBeds = Math.max(wardPatientsWithStatus.length, occupied + unassignedNodes);

    let normal = 0;
    let alertCritical = 0;
    let noSignal = 0;

    for (const row of wardPatientsWithStatus) {
      if (row.displayStatus === 'normal') normal += 1;
      else if (row.displayStatus === 'critical' || row.displayStatus === 'warning') {
        alertCritical += 1;
      } else {
        noSignal += 1;
      }
    }

    return {
      totalBeds,
      occupied,
      normal,
      alertCritical,
      noSignal,
    };
  }, [wardPatientsWithStatus, devices, selectedWard]);

  const pageSize = viewMode === 'bed' ? BED_VIEW_PAGE_SIZE : LIST_VIEW_PAGE_SIZE;
  const totalPages = Math.max(1, Math.ceil(filteredRows.length / pageSize));
  const safePage = Math.min(page, totalPages);
  const paginatedRows = useMemo(() => {
    const start = (safePage - 1) * pageSize;
    return filteredRows.slice(start, start + pageSize);
  }, [filteredRows, safePage, pageSize]);

  function handleViewModeChange(nextMode) {
    setViewMode(nextMode);
    setPage(1);
  }

  function handleWardChange(nextWard) {
    setSelectedWard(nextWard);
    setPage(1);
  }

  function handleSearchChange(val) {
    setSearchQuery(val);
    setPage(1);
  }

  function handleExportCsv() {
    const header = ['Bed', 'Patient ID', 'Patient Name', 'Ward', 'HR (bpm)', 'SpO2 (%)', 'Status', 'Last Recorded'];
    const lines = [
      header.join(','),
      ...filteredRows.map(({ patient, displayStatus }) => {
        const v = patient.latestVital;
        const isNoSig = displayStatus === 'no_signal';
        const cols = [
          patient.bedNumber ? `Bed ${patient.bedNumber}` : 'Unassigned',
          patient.patientCode,
          `"${(patient.fullName || '').replace(/"/g, '""')}"`,
          `"${(patient.ward || '').replace(/"/g, '""')}"`,
          !isNoSig && v?.heartRate != null ? Math.round(v.heartRate) : '',
          !isNoSig && v?.spo2 != null ? Math.round(v.spo2) : '',
          displayStatus,
          v?.recordedAt || '',
        ];
        return cols.join(',');
      }),
    ];

    const blob = new Blob([lines.join('\n')], { type: 'text/csv;charset=utf-8;' });
    const url = URL.createObjectURL(blob);
    const link = document.createElement('a');
    link.href = url;
    link.download = 'sentinel-ward-patients-beds.csv';
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
    URL.revokeObjectURL(url);
  }

  async function handleLogout() {
    if (!(await logout())) return;
    navigate('/login', { replace: true });
  }

  const wardTitle = selectedWard === 'all' ? 'All Wards' : selectedWard;

  return (
    <div className="dash-layout">
      <DashboardSidebar
        activeNav="patients-beds"
        activeAlertCount={alerts.length}
        onSelectNav={(id) => {
          if (id === 'patients-beds') setNavNotice('');
        }}
        isOpenMobile={mobileMenuOpen}
        onCloseMobile={() => setMobileMenuOpen(false)}
      />

      <div className="dash-workspace pb-workspace">
        <DashboardTopbar
          user={user}
          activeAlertCount={alerts.length}
          onAlertBellClick={() => navigate('/alerts')}
          onLogout={handleLogout}
          onOpenMobileSidebar={() => setMobileMenuOpen(true)}
        />

        <main className="dash-main pb-main">
          <div className="dash-page-header">
            <div className="dash-page-header__title-row">
              <span className="dash-page-header__bar" aria-hidden="true" />
              <h1 className="dash-page-header__title">Patients &amp; Beds</h1>
              {user?.role === 'admin' && (
                <button type="button" className="dash-btn-ack pb-add-hardware-bed" onClick={openHardwareBedForm} disabled={isLoading || availableGateways.length === 0}>
                  Add Hardware Bed
                </button>
              )}
            </div>
            <p className="dash-page-header__subtitle">
              Manage ward occupancy, bed status and connected patients
            </p>
          </div>

          {user?.role === 'admin' && hardwareBedForm && (
            <AddHardwareBedDialog
              gateways={availableGateways}
              initialValues={hardwareBedForm}
              onAdded={handleHardwareBedAdded}
              onClose={() => setHardwareBedForm(null)}
            />
          )}

          {navNotice && (
            <div className="dash-notice" role="status">
              <span>{navNotice}</span>
              <button
                type="button"
                className="dash-notice__close"
                onClick={() => setNavNotice('')}
                aria-label="Dismiss notice"
              >
                &times;
              </button>
            </div>
          )}

          {loadError && (
            <div className="dash-error-banner" role="alert">
              <span>{loadError}</span>
              <button type="button" className="dash-error-banner__retry" onClick={loadData}>
                Retry
              </button>
            </div>
          )}

          <PatientsSummaryCards
            totalBeds={summaryCounts.totalBeds}
            occupied={summaryCounts.occupied}
            normal={summaryCounts.normal}
            alertCritical={summaryCounts.alertCritical}
            noSignal={summaryCounts.noSignal}
          />

          <div className="pb-controls">
            <div className="pb-view-tabs" role="tablist" aria-label="Display mode">
              <button
                type="button"
                role="tab"
                aria-selected={viewMode === 'bed'}
                className={
                  viewMode === 'bed'
                    ? 'pb-view-tabs__btn pb-view-tabs__btn--active'
                    : 'pb-view-tabs__btn'
                }
                onClick={() => handleViewModeChange('bed')}
              >
                <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" strokeWidth="2" aria-hidden="true">
                  <path d="M3 7v11M3 15h18v3M21 15v-3a3 3 0 0 0-3-3H9v6" strokeLinecap="round" strokeLinejoin="round" />
                  <circle cx="6.2" cy="10.5" r="1.3" fill="currentColor" stroke="none" />
                </svg>
                <span>Bed View</span>
              </button>

              <button
                type="button"
                role="tab"
                aria-selected={viewMode === 'list'}
                className={
                  viewMode === 'list'
                    ? 'pb-view-tabs__btn pb-view-tabs__btn--active'
                    : 'pb-view-tabs__btn'
                }
                onClick={() => handleViewModeChange('list')}
              >
                <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" strokeWidth="1.9" aria-hidden="true">
                  <circle cx="9.5" cy="8.5" r="3.2" />
                  <path d="M3.5 19c1-3.3 3.2-4.8 6-4.8s5 1.5 6 4.8" strokeLinecap="round" />
                  <circle cx="17" cy="9.5" r="2.2" />
                  <path d="M16.5 14.5c2.2.4 3.8 1.6 4.5 4.2" strokeLinecap="round" />
                </svg>
                <span>Patient List</span>
              </button>
            </div>

            <div className="pb-filters">
              <select
                className="pb-ward-select"
                aria-label="Filter by ward"
                value={selectedWard}
                onChange={(e) => handleWardChange(e.target.value)}
              >
                <option value="all">All Wards</option>
                {wards.map((ward) => (
                  <option key={ward} value={ward}>
                    {ward}
                  </option>
                ))}
              </select>

              <div className="pb-search">
                <svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" strokeWidth="2" className="pb-search__icon" aria-hidden="true">
                  <circle cx="11" cy="11" r="7" />
                  <line x1="16.5" y1="16.5" x2="21" y2="21" strokeLinecap="round" />
                </svg>
                <input
                  type="search"
                  className="pb-search__input"
                  placeholder="Search patient / bed..."
                  aria-label="Search patient or bed"
                  value={searchQuery}
                  onChange={(e) => handleSearchChange(e.target.value)}
                />
              </div>
            </div>
          </div>

          {isLoading ? (
            <div className="dash-empty-card" role="status">
              Loading patients and bed assignments...
            </div>
          ) : (
            <>
              {viewMode === 'bed' && (
                <WardBedOverviewGrid
                  wardLabel={wardTitle}
                  rows={filteredRows}
                  onSelectPatient={(patientId) => navigate(`/patients/${patientId}`)}
                />
              )}

              <PatientBedDetailsTable
                rows={paginatedRows}
                totalCount={filteredRows.length}
                page={safePage}
                pageSize={pageSize}
                onPageChange={setPage}
                onViewPatient={(patientId) => navigate(`/patients/${patientId}`)}
                onExportCsv={handleExportCsv}
                nowMs={nowMs}
              />
            </>
          )}
        </main>

        <svg
          className="pb-bottom-wave"
          viewBox="0 0 1200 44"
          preserveAspectRatio="none"
          aria-hidden="true"
        >
          <path
            d="M0,44 C260,12 580,2 1200,32 L1200,44 Z"
            fill="#f2b334"
          />
          <path
            d="M0,44 C320,26 680,14 1200,40 L1200,44 Z"
            fill="#0d243a"
          />
        </svg>
      </div>
    </div>
  );
}
