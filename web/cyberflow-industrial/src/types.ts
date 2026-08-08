export interface TelemetryPoint {
  timestamp: string;
  flowRate: number; // L/min
  pressureInlet: number; // Bar
  pressureOutlet: number; // Bar
  turbidity: number; // NTU
  temperature: number; // °C
  powerKw: number; // kW
  pumpSpeedRpm: number; // RPM
}

export type ValveStatus = 'OPEN' | 'CLOSED' | 'THROTTLED' | 'FAULT' | 'CALIBRATING';

export interface ValveNode {
  id: string;
  name: string;
  zone: 'Main Intake' | 'Primary Clarifier' | 'Secondary Filtration' | 'High-Pressure Distribution' | 'Chemical Dosing';
  status: ValveStatus;
  openPercentage: number; // 0 - 100
  targetPercentage: number;
  flowRate: number; // L/min
  pressure: number; // Bar
  temperature: number; // °C
  mode: 'AUTO' | 'MANUAL';
  lastUpdated: string;
  actuatorType: 'Pneumatic' | 'Electric Motor' | 'Hydraulic';
}

export interface AlarmItem {
  id: string;
  timestamp: string;
  severity: 'CRITICAL' | 'WARNING' | 'INFO';
  code: string;
  source: string;
  message: string;
  acknowledged: boolean;
  type: 'PRESSURE_SPIKE' | 'VALVE_LEAK' | 'CAVITATION_RISK' | 'TURBIDITY_HIGH' | 'COMMUNICATION_TIMEOUT' | 'SYSTEM_OK';
}

export interface EdgePrediction {
  id: string;
  component: string;
  riskScore: number; // 0 - 100%
  category: 'Cavitation' | 'Bearing Wear' | 'Pipe Fouling' | 'Seal Leakage' | 'Pressure Surge';
  estimatedRULHours: number; // Remaining Useful Life
  status: 'OPTIMAL' | 'ATTENTION' | 'CRITICAL';
  recommendation: string;
}

export interface PlantOverviewMetrics {
  totalFlowRate: number; // L/min
  dailyVolumeM3: number;
  averagePressure: number; // Bar
  waterPurityPercent: number;
  activeValvesCount: number;
  totalValvesCount: number;
  systemEfficiencyPercent: number;
  edgeAiConfidencePercent: number;
  firebaseSynced: boolean;
  emergencyLockdown: boolean;
}
