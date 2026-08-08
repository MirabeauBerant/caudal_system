import React, { useState } from 'react';
import {
  ResponsiveContainer,
  LineChart,
  Line,
  BarChart,
  Bar,
  XAxis,
  YAxis,
  Tooltip,
  CartesianGrid,
} from 'recharts';
import { LineChart as ChartIcon, Download, Calendar, Activity } from 'lucide-react';
import { TelemetryPoint } from '../types';

interface AnalyticsChartsProps {
  history: TelemetryPoint[];
  dailyVolumeM3: number;
}

export const AnalyticsCharts: React.FC<AnalyticsChartsProps> = ({ history, dailyVolumeM3 }) => {
  const [timeRange, setTimeRange] = useState<'24H' | '7D' | '30D'>('24H');

  const dailyVolumeData = [
    { day: 'Mon', volume: 2140 },
    { day: 'Tue', volume: 2280 },
    { day: 'Wed', volume: 2190 },
    { day: 'Thu', volume: 2350 },
    { day: 'Fri', volume: 2420 },
    { day: 'Sat', volume: 2180 },
    { day: 'Sun', volume: dailyVolumeM3 },
  ];

  const exportCSV = () => {
    const headers = 'Timestamp,FlowRate,PressureInlet,PressureOutlet,Turbidity,Temperature,PowerKw\n';
    const rows = history
      .map(
        (p) =>
          `${p.timestamp},${p.flowRate},${p.pressureInlet},${p.pressureOutlet},${p.turbidity},${p.temperature},${p.powerKw}`
      )
      .join('\n');

    const blob = new Blob([headers + rows], { type: 'text/csv' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `CyberFlow_Telemetry_Export_${Date.now()}.csv`;
    a.click();
  };

  return (
    <div className="space-y-6">
      {/* Header & Export Control Bar */}
      <div className="glass-panel p-5 rounded-2xl border border-[#272935] flex flex-col sm:flex-row items-start sm:items-center justify-between gap-4">
        <div>
          <div className="flex items-center gap-2">
            <ChartIcon className="w-5 h-5 text-[#89ceff]" />
            <h2 className="text-xl font-bold text-[#e1e1f1] font-sans">
              Historical Fluid Analytics & Efficiency
            </h2>
          </div>
          <p className="text-xs text-[#bec8d2]/70 font-sans mt-0.5">
            Longitudinal trend correlation between pressure drops, energy consumption, and volumetric yields.
          </p>
        </div>

        <div className="flex items-center gap-3">
          <div className="flex items-center bg-[#191b26] p-1 rounded-lg border border-[#272935] text-xs font-mono">
            {(['24H', '7D', '30D'] as const).map((range) => (
              <button
                key={range}
                onClick={() => setTimeRange(range)}
                className={`px-3 py-1 rounded-md transition-all ${
                  timeRange === range
                    ? 'bg-[#0ea5e9] text-white font-bold'
                    : 'text-[#bec8d2] hover:text-[#e1e1f1]'
                }`}
              >
                {range}
              </button>
            ))}
          </div>

          <button
            onClick={exportCSV}
            className="px-3.5 py-1.5 rounded-lg bg-[#272935] border border-[#3e4850] text-[#bec8d2] text-xs font-mono font-medium hover:text-[#e1e1f1] hover:bg-[#323440] transition-all flex items-center gap-2"
          >
            <Download className="w-3.5 h-3.5 text-[#89ceff]" />
            <span>EXPORT CSV</span>
          </button>
        </div>
      </div>

      {/* Main Historical Multi-Axis Telemetry Line Chart */}
      <div className="glass-panel rounded-2xl p-6 border border-[#272935]">
        <div className="flex items-center justify-between mb-4">
          <h3 className="text-base font-bold text-[#e1e1f1] font-sans flex items-center gap-2">
            <Activity className="w-4 h-4 text-[#89ceff]" />
            <span>Differential Pressure vs Flow Dynamics ({timeRange})</span>
          </h3>
          <span className="text-xs font-mono text-[#bec8d2]/60">AVG ΔP: 0.42 Bar</span>
        </div>

        <div className="h-72 w-full">
          <ResponsiveContainer width="100%" height="100%">
            <LineChart data={history} margin={{ top: 10, right: 10, left: -20, bottom: 0 }}>
              <CartesianGrid strokeDasharray="3 3" stroke="#272935" vertical={false} />
              <XAxis dataKey="timestamp" stroke="#88929b" tick={{ fill: '#88929b', fontSize: 11, fontFamily: 'JetBrains Mono' }} />
              <YAxis yAxisId="left" stroke="#89ceff" tick={{ fill: '#89ceff', fontSize: 11, fontFamily: 'JetBrains Mono' }} />
              <YAxis yAxisId="right" orientation="right" stroke="#c0c1ff" tick={{ fill: '#c0c1ff', fontSize: 11, fontFamily: 'JetBrains Mono' }} />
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
              <Line
                yAxisId="left"
                type="monotone"
                dataKey="flowRate"
                name="Flow Rate (L/min)"
                stroke="#89ceff"
                strokeWidth={2.5}
                dot={false}
              />
              <Line
                yAxisId="right"
                type="monotone"
                dataKey="pressureInlet"
                name="Inlet Pressure (Bar)"
                stroke="#c0c1ff"
                strokeWidth={2}
                dot={false}
              />
            </LineChart>
          </ResponsiveContainer>
        </div>
      </div>

      {/* Daily Volume Bar Chart */}
      <div className="glass-panel rounded-2xl p-6 border border-[#272935]">
        <div className="flex items-center justify-between mb-4">
          <h3 className="text-base font-bold text-[#e1e1f1] font-sans flex items-center gap-2">
            <Calendar className="w-4 h-4 text-[#4edea3]" />
            <span>Weekly Water Volume Yield (m³)</span>
          </h3>
          <span className="text-xs font-mono text-[#4edea3] font-bold">TOTAL: 15,810 m³</span>
        </div>

        <div className="h-64 w-full">
          <ResponsiveContainer width="100%" height="100%">
            <BarChart data={dailyVolumeData} margin={{ top: 10, right: 10, left: -20, bottom: 0 }}>
              <CartesianGrid strokeDasharray="3 3" stroke="#272935" vertical={false} />
              <XAxis dataKey="day" stroke="#88929b" tick={{ fill: '#88929b', fontSize: 11, fontFamily: 'JetBrains Mono' }} />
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
              <Bar dataKey="volume" name="Volume (m³)" fill="#0ea5e9" radius={[6, 6, 0, 0]} />
            </BarChart>
          </ResponsiveContainer>
        </div>
      </div>
    </div>
  );
};
