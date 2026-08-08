import { useState, useEffect } from 'react';
import { Header } from './components/Header';
import { Sidebar, ViewTab } from './components/Sidebar';
import { FlowTelemetry } from './components/FlowTelemetry';
import { ValveControl } from './components/ValveControl';
import { InteractiveSchematic } from './components/InteractiveSchematic';
import { EdgeAIPredictions } from './components/EdgeAIPredictions';
import { AnalyticsCharts } from './components/AnalyticsCharts';
import { AlarmsLogs } from './components/AlarmsLogs';
import { AIInspectorModal } from './components/AIInspectorModal';

import {
  initialValves,
  initialAlarms,
  initialPredictions,
  generateInitialHistoryPoints,
} from './data/mockTelemetry';
import { ValveNode, AlarmItem, ValveStatus, PlantOverviewMetrics } from './types';

export default function App() {
  const [activeTab, setActiveTab] = useState<ViewTab>('OVERVIEW');
  const [isStreaming, setIsStreaming] = useState<boolean>(true);
  const [emergencyLockdown, setEmergencyLockdown] = useState<boolean>(false);

  const [valves, setValves] = useState<ValveNode[]>(initialValves);
  const [alarms, setAlarms] = useState<AlarmItem[]>(initialAlarms);
  const [predictions] = useState(initialPredictions);
  const [history, setHistory] = useState(generateInitialHistoryPoints(30));

  const [isAiModalOpen, setIsAiModalOpen] = useState(false);
  const [isLoadingAi, setIsLoadingAi] = useState(false);
  const [aiAnalysis, setAiAnalysis] = useState<any>(null);

  const [currentTime, setCurrentTime] = useState<string>(
    new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit', second: '2-digit' })
  );

  // Current telemetry point is latest history point
  const currentPoint = history[history.length - 1];

  // System clock ticker
  useEffect(() => {
    const timer = setInterval(() => {
      setCurrentTime(new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit', second: '2-digit' }));
    }, 1000);
    return () => clearInterval(timer);
  }, []);

  // Live telemetry stream ticker
  useEffect(() => {
    if (!isStreaming) return;

    const interval = setInterval(() => {
      const now = new Date();
      const timeStr = now.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit', second: '2-digit' });

      // Calculate total flow rate based on active valves
      const openValvesCount = valves.filter((v) => v.openPercentage > 0).length;
      const baseFlow = emergencyLockdown ? 0 : openValvesCount * 280 + Math.random() * 20 - 10;

      const newPoint = {
        timestamp: timeStr,
        flowRate: Math.max(0, Math.round(baseFlow)),
        pressureInlet: Number((6.2 + (Math.random() * 0.2 - 0.1)).toFixed(2)),
        pressureOutlet: Number((5.8 + (Math.random() * 0.2 - 0.1)).toFixed(2)),
        turbidity: Number((0.42 + (Math.random() * 0.04 - 0.02)).toFixed(2)),
        temperature: Number((18.4 + (Math.random() * 0.2 - 0.1)).toFixed(1)),
        powerKw: Number((48.5 + (Math.random() * 1.2 - 0.6)).toFixed(1)),
        pumpSpeedRpm: Math.round(currentPoint.pumpSpeedRpm + (Math.random() * 10 - 5)),
      };

      setHistory((prev) => [...prev.slice(1), newPoint]);

      // Occasionally trigger random micro telemetry events for realism
      if (Math.random() < 0.08) {
        const randomSpike = Math.random() > 0.5;
        if (randomSpike) {
          const newAlarm: AlarmItem = {
            id: `ALM-${Math.floor(1000 + Math.random() * 9000)}`,
            timestamp: timeStr,
            severity: 'WARNING',
            code: 'W-PRS-TRANSIENT',
            source: 'Manifold Line B',
            message: 'Acoustic micro-transient detected on high pressure return',
            acknowledged: false,
            type: 'PRESSURE_SPIKE',
          };
          setAlarms((prev) => [newAlarm, ...prev]);
        }
      }
    }, 1200);

    return () => clearInterval(interval);
  }, [isStreaming, valves, emergencyLockdown, currentPoint]);

  // Derived metrics
  const activeValvesCount = valves.filter((v) => v.openPercentage > 0).length;
  const metrics: PlantOverviewMetrics = {
    totalFlowRate: emergencyLockdown ? 0 : currentPoint.flowRate,
    dailyVolumeM3: 2420,
    averagePressure: currentPoint.pressureInlet,
    waterPurityPercent: 99.6,
    activeValvesCount,
    totalValvesCount: valves.length,
    systemEfficiencyPercent: emergencyLockdown ? 0 : 94.8,
    edgeAiConfidencePercent: 98.4,
    firebaseSynced: true,
    emergencyLockdown,
  };

  // Handlers
  const handleToggleStreaming = () => setIsStreaming(!isStreaming);

  const handleEmergencyStop = () => {
    const nextState = !emergencyLockdown;
    setEmergencyLockdown(nextState);

    if (nextState) {
      // Force close all valves in emergency lockdown
      setValves((prev) =>
        prev.map((v) => ({
          ...v,
          status: 'CLOSED' as ValveStatus,
          openPercentage: 0,
          targetPercentage: 0,
          flowRate: 0,
        }))
      );

      const emergencyAlarm: AlarmItem = {
        id: `ALM-EMERGENCY-${Date.now().toString().slice(-4)}`,
        timestamp: currentTime,
        severity: 'CRITICAL',
        code: 'E-STOP-LOCKDOWN',
        source: 'Mission Control Panel',
        message: 'EMERGENCY LOCKDOWN ACTIVATED: All actuators driven to failsafe isolation',
        acknowledged: false,
        type: 'PRESSURE_SPIKE',
      };
      setAlarms((prev) => [emergencyAlarm, ...prev]);
    }
  };

  const handleUpdateValvePercentage = (id: string, percentage: number) => {
    if (emergencyLockdown) return;
    setValves((prev) =>
      prev.map((v) => {
        if (v.id === id) {
          const status: ValveStatus =
            percentage === 0 ? 'CLOSED' : percentage >= 95 ? 'OPEN' : 'THROTTLED';
          return {
            ...v,
            openPercentage: percentage,
            targetPercentage: percentage,
            status,
            flowRate: Math.round((percentage / 100) * 1200),
          };
        }
        return v;
      })
    );
  };

  const handleToggleValveMode = (id: string) => {
    if (emergencyLockdown) return;
    setValves((prev) =>
      prev.map((v) => (v.id === id ? { ...v, mode: v.mode === 'AUTO' ? 'MANUAL' : 'AUTO' } : v))
    );
  };

  const handleToggleValveStatus = (id: string, explicitStatus?: ValveStatus) => {
    if (emergencyLockdown) return;
    setValves((prev) =>
      prev.map((v) => {
        if (v.id === id) {
          const targetOpen = explicitStatus ? (explicitStatus === 'OPEN' ? 100 : 0) : v.openPercentage > 0 ? 0 : 100;
          const status: ValveStatus = targetOpen === 0 ? 'CLOSED' : 'OPEN';
          return {
            ...v,
            openPercentage: targetOpen,
            targetPercentage: targetOpen,
            status,
            flowRate: targetOpen === 0 ? 0 : 1200,
          };
        }
        return v;
      })
    );
  };

  const handleApplyPreset = (type: 'OPEN_ALL' | 'CLOSE_ALL' | 'BALANCED') => {
    if (emergencyLockdown && type !== 'CLOSE_ALL') return;

    setValves((prev) =>
      prev.map((v) => {
        let pct = 80;
        if (type === 'OPEN_ALL') pct = 100;
        if (type === 'CLOSE_ALL') pct = 0;

        const status: ValveStatus = pct === 0 ? 'CLOSED' : pct >= 95 ? 'OPEN' : 'THROTTLED';
        return {
          ...v,
          openPercentage: pct,
          targetPercentage: pct,
          status,
          flowRate: Math.round((pct / 100) * 1200),
        };
      })
    );
  };

  const handleUpdatePumpSpeed = (newRpm: number) => {
    setHistory((prev) => {
      const updated = [...prev];
      const last = updated[updated.length - 1];
      updated[updated.length - 1] = {
        ...last,
        pumpSpeedRpm: newRpm,
        flowRate: Math.round(1000 + (newRpm / 2400) * 800),
      };
      return updated;
    });
  };

  const handleAcknowledgeAlarm = (id: string) => {
    setAlarms((prev) =>
      prev.map((a) => (a.id === id ? { ...a, acknowledged: true } : a))
    );
  };

  const handleClearAcknowledged = () => {
    setAlarms((prev) => prev.filter((a) => !a.acknowledged));
  };

  const handleAddLogEntry = (message: string) => {
    const customLog: AlarmItem = {
      id: `LOG-${Date.now().toString().slice(-4)}`,
      timestamp: currentTime,
      severity: 'INFO',
      code: 'OPERATOR-LOG',
      source: 'Control Room Console',
      message,
      acknowledged: true,
      type: 'SYSTEM_OK',
    };
    setAlarms((prev) => [customLog, ...prev]);
  };

  // Call Gemini API via Server
  const handleRequestDiagnosis = async () => {
    setIsAiModalOpen(true);
    setIsLoadingAi(true);

    try {
      const res = await fetch('/api/ai-diagnostics', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          telemetry: currentPoint,
          valves,
          alarms: alarms.slice(0, 5),
        }),
      });

      const data = await res.json();
      if (data.success && data.analysis) {
        setAiAnalysis(data.analysis);
      }
    } catch (err) {
      console.error('Error fetching AI diagnostic analysis:', err);
    } finally {
      setIsLoadingAi(false);
    }
  };

  const handleApplyAiRecommendations = () => {
    handleApplyPreset('BALANCED');
    const log: AlarmItem = {
      id: `AI-EXEC-${Date.now().toString().slice(-4)}`,
      timestamp: currentTime,
      severity: 'INFO',
      code: 'GEMINI-EXEC',
      source: 'Neural Edge Assistant',
      message: 'Applied Gemini Prescriptive Action Plan: Balanced setpoints restored to 80%',
      acknowledged: true,
      type: 'SYSTEM_OK',
    };
    setAlarms((prev) => [log, ...prev]);
  };

  const unacknowledgedAlarmsCount = alarms.filter((a) => !a.acknowledged).length;
  const attentionPredictionsCount = predictions.filter((p) => p.status === 'ATTENTION').length;

  return (
    <div className="min-h-screen bg-[#11131d] text-[#e1e1f1] flex flex-col font-sans selection:bg-[#0ea5e9]/30 selection:text-[#89ceff]">
      {/* Top SCADA Mission Control Navigation */}
      <Header
        metrics={metrics}
        isStreaming={isStreaming}
        onToggleStreaming={handleToggleStreaming}
        onEmergencyStop={handleEmergencyStop}
        currentTime={currentTime}
      />

      <div className="flex-1 flex flex-col md:flex-row">
        {/* Navigation Sidebar */}
        <Sidebar
          activeTab={activeTab}
          onSelectTab={setActiveTab}
          unacknowledgedAlarmsCount={unacknowledgedAlarmsCount}
          attentionPredictionsCount={attentionPredictionsCount}
        />

        {/* Main Content Workspace Canvas */}
        <main className="flex-1 p-4 lg:p-6 overflow-y-auto space-y-6">
          {activeTab === 'OVERVIEW' && (
            <FlowTelemetry
              history={history}
              currentPoint={currentPoint}
              metrics={metrics}
              onUpdatePumpSpeed={handleUpdatePumpSpeed}
              onRequestDiagnosis={handleRequestDiagnosis}
            />
          )}

          {activeTab === 'VALVES' && (
            <ValveControl
              valves={valves}
              onUpdateValvePercentage={handleUpdateValvePercentage}
              onToggleValveMode={handleToggleValveMode}
              onToggleValveStatus={handleToggleValveStatus}
              onApplyPreset={handleApplyPreset}
              emergencyLockdown={emergencyLockdown}
            />
          )}

          {activeTab === 'SCHEMATIC' && (
            <InteractiveSchematic
              valves={valves}
              telemetry={currentPoint}
              onSelectValve={(id) => console.log('Selected valve:', id)}
              onToggleValveStatus={(id) => handleToggleValveStatus(id)}
            />
          )}

          {activeTab === 'EDGE_AI' && (
            <EdgeAIPredictions
              predictions={predictions}
              onRequestDiagnosis={handleRequestDiagnosis}
              isLoadingAi={isLoadingAi}
            />
          )}

          {activeTab === 'ANALYTICS' && (
            <AnalyticsCharts
              history={history}
              dailyVolumeM3={metrics.dailyVolumeM3}
            />
          )}

          {activeTab === 'LOGS' && (
            <AlarmsLogs
              alarms={alarms}
              onAcknowledgeAlarm={handleAcknowledgeAlarm}
              onClearAcknowledged={handleClearAcknowledged}
              onAddLogEntry={handleAddLogEntry}
            />
          )}
        </main>
      </div>

      {/* Gemini AI Diagnostic Modal Drawer */}
      <AIInspectorModal
        isOpen={isAiModalOpen}
        onClose={() => setIsAiModalOpen(false)}
        analysis={aiAnalysis}
        isLoading={isLoadingAi}
        onApplyRecommendations={handleApplyAiRecommendations}
      />
    </div>
  );
}
