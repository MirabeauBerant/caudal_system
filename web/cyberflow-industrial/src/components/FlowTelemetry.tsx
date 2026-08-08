import React, { useState } from 'react';
import {
  ResponsiveContainer,
  AreaChart,
  Area,
  XAxis,
  YAxis,
  Tooltip,
  CartesianGrid,
} from 'recharts';
import { Gauge, Droplets, Thermometer, Zap, ShieldCheck, Activity, SlidersHorizontal } from 'lucide-react';
import { TelemetryPoint, PlantOverviewMetrics } from '../types';

interface FlowTelemetryProps {
  history: TelemetryPoint[];
  currentPoint: TelemetryPoint;
  metrics: PlantOverviewMetrics;
  onUpdatePumpSpeed: (newSpeedRpm: number) => void;
  onRequestDiagnosis: () => void;
}

export const FlowTelemetry: React.FC<FlowTelemetryProps> = ({
  history,
  currentPoint,
  metrics,
  onUpdatePumpSpeed,
  onRequestDiagnosis,
}) => {
  const [selectedMetric, setSelectedMetric] = useState<'flowRate' | 'pressure' | 'turbidity' | 'power'>('flowRate');

  // Image path generated earlier
  const plantImage = '/src/assets/images/water_treatment_plant_1786064187245.jpg';

  return (
    <div className="space-y-6">
      {/* Top Hero Banner & SCADA Plant Status */}
      <div className="relative rounded-2xl overflow-hidden glass-panel border border-[#272935] p-6">
        <div
          className="absolute inset-0 opacity-25 bg-cover bg-center pointer-events-none"
          style={{ backgroundImage: `url(${plantImage})` }}
        />
        <div className="absolute inset-0 bg-gradient-to-r from-[#11131d] via-[#11131d]/90 to-transparent pointer-events-none" />

        <div className="relative z-10 flex flex-col lg:flex-row items-start lg:items-center justify-between gap-6">
          <div className="space-y-2 max-w-2xl">
            <div className="inline-flex items-center gap-2 px-3 py-1 rounded-full bg-[#0ea5e9]/20 border border-[#0ea5e9]/40 text-[#89ceff] text-xs font-mono font-medium">
              <Activity className="w-3.5 h-3.5 animate-pulse text-[#89ceff]" />
              <span>LIVE INDUSTRIAL FLUID STREAM</span>
            </div>
            <h2 className="text-2xl lg:text-3xl font-bold text-[#e1e1f1] font-sans tracking-tight">
              SCADA Water Intake & High-Pressure Telemetry
            </h2>
            <p className="text-sm text-[#bec8d2]/80 leading-relaxed font-sans">
              Real-time Edge IoT sensors monitor hydraulic laminar dynamics, differential pressure drops across membrane filters, and water turbidity across Plant Zone 09.
            </p>
          </div>

          <div className="flex flex-wrap items-center gap-3">
            <button
              onClick={onRequestDiagnosis}
              className="px-4 py-2.5 rounded-lg bg-gradient-to-r from-[#0ea5e9] to-[#3131c0] text-white font-mono text-xs font-bold uppercase tracking-wider shadow-lg shadow-[#0ea5e9]/25 hover:brightness-110 transition-all flex items-center gap-2"
            >
              <Zap className="w-4 h-4 text-[#89ceff]" />
              <span>GEMINI EDGE-AI DIAGNOSIS</span>
            </button>
          </div>
        </div>
      </div>

      {/* Numerical Telemetry Metric Readout Cards */}
      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
        {/* Flow Rate */}
        <div
          onClick={() => setSelectedMetric('flowRate')}
          className={`glass-panel p-5 rounded-xl cursor-pointer transition-all duration-200 border ${
            selectedMetric === 'flowRate' ? 'glass-panel-active border-[#0ea5e9]/60' : 'hover:border-[#3e4850]'
          }`}
        >
          <div className="flex items-center justify-between mb-3">
            <span className="text-xs font-mono text-[#bec8d2]/70 uppercase tracking-wider">Flow Rate</span>
            <span className="px-2 py-0.5 text-[10px] font-mono rounded bg-[#0ea5e9]/20 text-[#89ceff] font-bold">
              L/MIN
            </span>
          </div>
          <div className="flex items-baseline justify-between">
            <div className="text-3xl font-bold font-mono text-[#89ceff] tracking-tight">
              {currentPoint.flowRate.toLocaleString()}
            </div>
            <Droplets className="w-6 h-6 text-[#89ceff]/60" />
          </div>
          <div className="mt-3 pt-3 border-t border-[#272935] flex items-center justify-between text-xs font-mono text-[#bec8d2]/60">
            <span>Peak Today: 1,620 L/m</span>
            <span className="text-[#4edea3]">Laminar Flow</span>
          </div>
        </div>

        {/* Inlet / Outlet Pressure */}
        <div
          onClick={() => setSelectedMetric('pressure')}
          className={`glass-panel p-5 rounded-xl cursor-pointer transition-all duration-200 border ${
            selectedMetric === 'pressure' ? 'glass-panel-active border-[#c0c1ff]/60' : 'hover:border-[#3e4850]'
          }`}
        >
          <div className="flex items-center justify-between mb-3">
            <span className="text-xs font-mono text-[#bec8d2]/70 uppercase tracking-wider">Inlet Pressure</span>
            <span className="px-2 py-0.5 text-[10px] font-mono rounded bg-[#3131c0]/30 text-[#c0c1ff] font-bold">
              BAR
            </span>
          </div>
          <div className="flex items-baseline justify-between">
            <div className="text-3xl font-bold font-mono text-[#c0c1ff] tracking-tight">
              {currentPoint.pressureInlet}
            </div>
            <Gauge className="w-6 h-6 text-[#c0c1ff]/60" />
          </div>
          <div className="mt-3 pt-3 border-t border-[#272935] flex items-center justify-between text-xs font-mono text-[#bec8d2]/60">
            <span>Outlet: {currentPoint.pressureOutlet} Bar</span>
            <span className="text-[#89ceff]">ΔP: {(currentPoint.pressureInlet - currentPoint.pressureOutlet).toFixed(2)} Bar</span>
          </div>
        </div>

        {/* Water Turbidity */}
        <div
          onClick={() => setSelectedMetric('turbidity')}
          className={`glass-panel p-5 rounded-xl cursor-pointer transition-all duration-200 border ${
            selectedMetric === 'turbidity' ? 'glass-panel-active border-[#4edea3]/60' : 'hover:border-[#3e4850]'
          }`}
        >
          <div className="flex items-center justify-between mb-3">
            <span className="text-xs font-mono text-[#bec8d2]/70 uppercase tracking-wider">Turbidity Index</span>
            <span className="px-2 py-0.5 text-[10px] font-mono rounded bg-[#00b17b]/20 text-[#4edea3] font-bold">
              NTU
            </span>
          </div>
          <div className="flex items-baseline justify-between">
            <div className="text-3xl font-bold font-mono text-[#4edea3] tracking-tight">
              {currentPoint.turbidity}
            </div>
            <ShieldCheck className="w-6 h-6 text-[#4edea3]/60" />
          </div>
          <div className="mt-3 pt-3 border-t border-[#272935] flex items-center justify-between text-xs font-mono text-[#bec8d2]/60">
            <span>Purity: {metrics.waterPurityPercent}%</span>
            <span className="text-[#4edea3]">EPA Compliant</span>
          </div>
        </div>

        {/* Pump Power & RPM */}
        <div
          onClick={() => setSelectedMetric('power')}
          className={`glass-panel p-5 rounded-xl cursor-pointer transition-all duration-200 border ${
            selectedMetric === 'power' ? 'glass-panel-active border-[#89ceff]/60' : 'hover:border-[#3e4850]'
          }`}
        >
          <div className="flex items-center justify-between mb-3">
            <span className="text-xs font-mono text-[#bec8d2]/70 uppercase tracking-wider">Booster Power</span>
            <span className="px-2 py-0.5 text-[10px] font-mono rounded bg-[#272935] text-[#bec8d2] font-bold">
              KW
            </span>
          </div>
          <div className="flex items-baseline justify-between">
            <div className="text-3xl font-bold font-mono text-[#e1e1f1] tracking-tight">
              {currentPoint.powerKw}
            </div>
            <Zap className="w-6 h-6 text-[#89ceff]/80" />
          </div>
          <div className="mt-3 pt-3 border-t border-[#272935] flex items-center justify-between text-xs font-mono text-[#bec8d2]/60">
            <span>Speed: {currentPoint.pumpSpeedRpm} RPM</span>
            <span className="text-[#c0c1ff]">Temp: {currentPoint.temperature}°C</span>
          </div>
        </div>
      </div>

      {/* Main High-Density Telemetry Stream Chart */}
      <div className="glass-panel rounded-2xl p-6 border border-[#272935]">
        <div className="flex flex-col sm:flex-row items-start sm:items-center justify-between gap-4 mb-6">
          <div>
            <h3 className="text-base font-bold text-[#e1e1f1] font-sans flex items-center gap-2">
              <span>Real-Time Hydraulic Data Stream</span>
              <span className="px-2 py-0.5 text-[10px] font-mono bg-[#0ea5e9]/20 text-[#89ceff] border border-[#0ea5e9]/40 rounded">
                1000ms SAMPLING
              </span>
            </h3>
            <p className="text-xs text-[#bec8d2]/70 font-sans mt-0.5">
              Live telemetry curves comparing volumetric flow rate, multi-stage pressures, and filter turbidity.
            </p>
          </div>

          <div className="flex items-center gap-2 bg-[#191b26] p-1 rounded-lg border border-[#272935] text-xs font-mono">
            <button
              onClick={() => setSelectedMetric('flowRate')}
              className={`px-3 py-1.5 rounded-md transition-all ${
                selectedMetric === 'flowRate' ? 'bg-[#0ea5e9] text-white font-semibold' : 'text-[#bec8d2] hover:text-[#e1e1f1]'
              }`}
            >
              Flow Rate
            </button>
            <button
              onClick={() => setSelectedMetric('pressure')}
              className={`px-3 py-1.5 rounded-md transition-all ${
                selectedMetric === 'pressure' ? 'bg-[#3131c0] text-white font-semibold' : 'text-[#bec8d2] hover:text-[#e1e1f1]'
              }`}
            >
              Pressure
            </button>
            <button
              onClick={() => setSelectedMetric('turbidity')}
              className={`px-3 py-1.5 rounded-md transition-all ${
                selectedMetric === 'turbidity' ? 'bg-[#00b17b] text-white font-semibold' : 'text-[#bec8d2] hover:text-[#e1e1f1]'
              }`}
            >
              Turbidity
            </button>
          </div>
        </div>

        <div className="h-72 w-full">
          <ResponsiveContainer width="100%" height="100%">
            <AreaChart data={history} margin={{ top: 10, right: 10, left: -20, bottom: 0 }}>
              <defs>
                <linearGradient id="flowGlow" x1="0" y1="0" x2="0" y2="1">
                  <stop offset="5%" stopColor="#0ea5e9" stopOpacity={0.4} />
                  <stop offset="95%" stopColor="#0ea5e9" stopOpacity={0.0} />
                </linearGradient>
                <linearGradient id="pressureGlow" x1="0" y1="0" x2="0" y2="1">
                  <stop offset="5%" stopColor="#c0c1ff" stopOpacity={0.4} />
                  <stop offset="95%" stopColor="#c0c1ff" stopOpacity={0.0} />
                </linearGradient>
                <linearGradient id="turbidityGlow" x1="0" y1="0" x2="0" y2="1">
                  <stop offset="5%" stopColor="#4edea3" stopOpacity={0.4} />
                  <stop offset="95%" stopColor="#4edea3" stopOpacity={0.0} />
                </linearGradient>
              </defs>
              <CartesianGrid strokeDasharray="3 3" stroke="#272935" vertical={false} />
              <XAxis dataKey="timestamp" stroke="#88929b" tick={{ fill: '#88929b', fontSize: 11, fontFamily: 'JetBrains Mono' }} />
              <YAxis stroke="#88929b" tick={{ fill: '#88929b', fontSize: 11, fontFamily: 'JetBrains Mono' }} />
              <Tooltip
                contentStyle={{
                  backgroundColor: '#191b26',
                  borderColor: '#3e4850',
                  borderRadius: '8px',
                  color: '#e1e1f1',
                  fontFamily: 'JetBrains Mono',
                  fontSize: '12px',
                }}
              />
              {selectedMetric === 'flowRate' && (
                <Area
                  type="monotone"
                  dataKey="flowRate"
                  name="Flow Rate (L/min)"
                  stroke="#89ceff"
                  strokeWidth={2.5}
                  fillOpacity={1}
                  fill="url(#flowGlow)"
                />
              )}
              {selectedMetric === 'pressure' && (
                <>
                  <Area
                    type="monotone"
                    dataKey="pressureInlet"
                    name="Inlet Pressure (Bar)"
                    stroke="#c0c1ff"
                    strokeWidth={2}
                    fillOpacity={1}
                    fill="url(#pressureGlow)"
                  />
                  <Area
                    type="monotone"
                    dataKey="pressureOutlet"
                    name="Outlet Pressure (Bar)"
                    stroke="#4edea3"
                    strokeWidth={2}
                    fill="none"
                  />
                </>
              )}
              {selectedMetric === 'turbidity' && (
                <Area
                  type="monotone"
                  dataKey="turbidity"
                  name="Turbidity (NTU)"
                  stroke="#4edea3"
                  strokeWidth={2.5}
                  fillOpacity={1}
                  fill="url(#turbidityGlow)"
                />
              )}
            </AreaChart>
          </ResponsiveContainer>
        </div>

        {/* Pump Control Slider */}
        <div className="mt-6 pt-5 border-t border-[#272935] flex flex-col sm:flex-row items-center justify-between gap-4 bg-[#191b26]/50 p-4 rounded-xl border border-[#272935]">
          <div className="flex items-center gap-3">
            <SlidersHorizontal className="w-5 h-5 text-[#89ceff]" />
            <div>
              <div className="text-xs font-mono font-bold text-[#e1e1f1] uppercase">
                Booster Pump P-301 Speed Control
              </div>
              <div className="text-[11px] text-[#bec8d2]/60 font-sans">
                Adjust impeller speed directly on Edge Drive Controller to test dynamic pressure response.
              </div>
            </div>
          </div>

          <div className="flex items-center gap-4 w-full sm:w-auto">
            <input
              type="range"
              min="1200"
              max="2400"
              step="50"
              value={currentPoint.pumpSpeedRpm}
              onChange={(e) => onUpdatePumpSpeed(parseInt(e.target.value, 10))}
              className="w-full sm:w-48 h-2 bg-[#272935] rounded-lg appearance-none cursor-pointer accent-[#0ea5e9]"
            />
            <span className="text-sm font-mono font-bold text-[#89ceff] w-20 text-right">
              {currentPoint.pumpSpeedRpm} RPM
            </span>
          </div>
        </div>
      </div>
    </div>
  );
};
