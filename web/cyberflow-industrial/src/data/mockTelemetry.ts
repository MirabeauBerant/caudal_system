import { TelemetryPoint, ValveNode, AlarmItem, EdgePrediction, PlantOverviewMetrics } from '../types';

export const initialValves: ValveNode[] = [
  {
    id: 'V-101',
    name: 'Main Intake Gate Valve',
    zone: 'Main Intake',
    status: 'OPEN',
    openPercentage: 100,
    targetPercentage: 100,
    flowRate: 1420,
    pressure: 6.4,
    temperature: 18.2,
    mode: 'AUTO',
    lastUpdated: 'JUST NOW',
    actuatorType: 'Hydraulic',
  },
  {
    id: 'V-102',
    name: 'Clarifier Bypass Throttle',
    zone: 'Primary Clarifier',
    status: 'THROTTLED',
    openPercentage: 45,
    targetPercentage: 45,
    flowRate: 640,
    pressure: 4.8,
    temperature: 18.5,
    mode: 'AUTO',
    lastUpdated: 'JUST NOW',
    actuatorType: 'Electric Motor',
  },
  {
    id: 'V-201',
    name: 'Filtration Bank A Isolation',
    zone: 'Secondary Filtration',
    status: 'OPEN',
    openPercentage: 90,
    targetPercentage: 90,
    flowRate: 1180,
    pressure: 5.2,
    temperature: 19.0,
    mode: 'AUTO',
    lastUpdated: 'JUST NOW',
    actuatorType: 'Pneumatic',
  },
  {
    id: 'V-202',
    name: 'Backwash Discharge Solenoid',
    zone: 'Secondary Filtration',
    status: 'CLOSED',
    openPercentage: 0,
    targetPercentage: 0,
    flowRate: 0,
    pressure: 0.2,
    temperature: 17.8,
    mode: 'MANUAL',
    lastUpdated: 'JUST NOW',
    actuatorType: 'Pneumatic',
  },
  {
    id: 'V-301',
    name: 'High-Pressure Booster Valve',
    zone: 'High-Pressure Distribution',
    status: 'OPEN',
    openPercentage: 85,
    targetPercentage: 85,
    flowRate: 1350,
    pressure: 8.9,
    temperature: 20.1,
    mode: 'AUTO',
    lastUpdated: 'JUST NOW',
    actuatorType: 'Electric Motor',
  },
  {
    id: 'V-302',
    name: 'Chemical Dosing Control V3',
    zone: 'Chemical Dosing',
    status: 'THROTTLED',
    openPercentage: 25,
    targetPercentage: 25,
    flowRate: 120,
    pressure: 3.1,
    temperature: 21.4,
    mode: 'AUTO',
    lastUpdated: 'JUST NOW',
    actuatorType: 'Pneumatic',
  },
];

export const initialAlarms: AlarmItem[] = [
  {
    id: 'ALM-9042',
    timestamp: new Date(Date.now() - 1000 * 60 * 3).toLocaleTimeString(),
    severity: 'WARNING',
    code: 'W-CAV-02',
    source: 'Booster Pump P-301',
    message: 'NPSH Margin low - Micro-cavitation risk elevated at 8.9 Bar',
    acknowledged: false,
    type: 'CAVITATION_RISK',
  },
  {
    id: 'ALM-9041',
    timestamp: new Date(Date.now() - 1000 * 60 * 18).toLocaleTimeString(),
    severity: 'INFO',
    code: 'I-FLT-88',
    source: 'Filtration Bank A',
    message: 'Automated sand bed rinse routine synchronized successfully',
    acknowledged: true,
    type: 'SYSTEM_OK',
  },
  {
    id: 'ALM-9040',
    timestamp: new Date(Date.now() - 1000 * 60 * 42).toLocaleTimeString(),
    severity: 'CRITICAL',
    code: 'E-PRS-09',
    source: 'Main Intake Gate V-101',
    message: 'Transient pressure spike detected (+1.8 Bar in 250ms)',
    acknowledged: true,
    type: 'PRESSURE_SPIKE',
  },
];

export const initialPredictions: EdgePrediction[] = [
  {
    id: 'PRD-01',
    component: 'Pump P-301 Impeller',
    riskScore: 78,
    category: 'Cavitation',
    estimatedRULHours: 340,
    status: 'ATTENTION',
    recommendation: 'Increase inlet pressure by 0.4 Bar or throttle valve V-301 to 75% to reduce turbulent suction.',
  },
  {
    id: 'PRD-02',
    component: 'Intake Valve V-101 Seal',
    riskScore: 24,
    category: 'Seal Leakage',
    estimatedRULHours: 1850,
    status: 'OPTIMAL',
    recommendation: 'Seal integrity standard. Routine acoustic ultrasonic scan recommended in 30 days.',
  },
  {
    id: 'PRD-03',
    component: 'Filtration Line B Manifold',
    riskScore: 62,
    category: 'Pipe Fouling',
    estimatedRULHours: 520,
    status: 'ATTENTION',
    recommendation: 'Sediment accumulation detected. Schedule backwash rinse cycle within next 12 operating hours.',
  },
  {
    id: 'PRD-04',
    component: 'Clarifier Drive Motor M-102',
    riskScore: 12,
    category: 'Bearing Wear',
    estimatedRULHours: 4200,
    status: 'OPTIMAL',
    recommendation: 'Vibration spectrum nominal. Thermal signature stable at 44.2°C.',
  },
];

export function generateInitialHistoryPoints(count: number = 30): TelemetryPoint[] {
  const points: TelemetryPoint[] = [];
  const now = Date.now();
  for (let i = count - 1; i >= 0; i--) {
    const time = new Date(now - i * 10000);
    const timeStr = time.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit', second: '2-digit' });
    const noise = (Math.sin(i / 2) + Math.cos(i / 3)) * 12;
    points.push({
      timestamp: timeStr,
      flowRate: Math.round(1450 + noise * 4 + Math.random() * 15),
      pressureInlet: Number((6.2 + Math.sin(i / 4) * 0.4 + Math.random() * 0.1).toFixed(2)),
      pressureOutlet: Number((5.8 + Math.cos(i / 4) * 0.3 + Math.random() * 0.1).toFixed(2)),
      turbidity: Number((0.42 + Math.random() * 0.08).toFixed(2)),
      temperature: Number((18.4 + Math.sin(i / 10) * 0.2).toFixed(1)),
      powerKw: Number((48.5 + noise * 0.5).toFixed(1)),
      pumpSpeedRpm: Math.round(1750 + noise * 3),
    });
  }
  return points;
}
