import React from 'react';
import { BrainCircuit, Cpu, AlertTriangle, ShieldCheck, Zap, ArrowRight, Clock } from 'lucide-react';
import { EdgePrediction } from '../types';

interface EdgeAIPredictionsProps {
  predictions: EdgePrediction[];
  onRequestDiagnosis: () => void;
  isLoadingAi: boolean;
}

export const EdgeAIPredictions: React.FC<EdgeAIPredictionsProps> = ({
  predictions,
  onRequestDiagnosis,
  isLoadingAi,
}) => {
  const edgeUnitImage = '/src/assets/images/edge_controller_unit_1786064205725.jpg';

  return (
    <div className="space-y-6">
      {/* Edge Gateway Hero Header */}
      <div className="relative rounded-2xl overflow-hidden glass-panel border border-[#272935] p-6">
        <div
          className="absolute inset-0 opacity-20 bg-cover bg-center pointer-events-none"
          style={{ backgroundImage: `url(${edgeUnitImage})` }}
        />
        <div className="absolute inset-0 bg-gradient-to-r from-[#11131d] via-[#11131d]/90 to-transparent pointer-events-none" />

        <div className="relative z-10 flex flex-col md:flex-row items-start md:items-center justify-between gap-6">
          <div className="space-y-2 max-w-2xl">
            <div className="inline-flex items-center gap-2 px-3 py-1 rounded-full bg-[#c0c1ff]/20 border border-[#c0c1ff]/40 text-[#c0c1ff] text-xs font-mono font-medium">
              <BrainCircuit className="w-3.5 h-3.5 animate-pulse text-[#c0c1ff]" />
              <span>EDGE NEURAL INFERENCE ENGINE</span>
            </div>
            <h2 className="text-2xl font-bold text-[#e1e1f1] font-sans tracking-tight">
              Predictive Anomaly Detection & RUL Analytics
            </h2>
            <p className="text-sm text-[#bec8d2]/80 font-sans">
              Continuous spectral vibration analysis, fluid turbulence modeling, and seal degradation algorithms trained on 4.8 million SCADA telemetry samples.
            </p>
          </div>

          <button
            onClick={onRequestDiagnosis}
            disabled={isLoadingAi}
            className="px-5 py-3 rounded-xl bg-gradient-to-r from-[#0ea5e9] to-[#3131c0] text-white font-mono text-xs font-bold uppercase tracking-wider shadow-xl shadow-[#0ea5e9]/25 hover:brightness-110 transition-all flex items-center gap-2.5 disabled:opacity-50"
          >
            {isLoadingAi ? (
              <Cpu className="w-4 h-4 animate-spin text-[#89ceff]" />
            ) : (
              <Zap className="w-4 h-4 text-[#89ceff]" />
            )}
            <span>{isLoadingAi ? 'RUNNING NEURAL AUDIT...' : 'DEEP GEMINI SCADA AUDIT'}</span>
          </button>
        </div>
      </div>

      {/* Edge AI Prediction Cards Grid */}
      <div className="grid grid-cols-1 md:grid-cols-2 gap-5">
        {predictions.map((prd) => {
          const isAttention = prd.status === 'ATTENTION';
          const isCritical = prd.status === 'CRITICAL';

          return (
            <div
              key={prd.id}
              className={`glass-panel rounded-2xl p-5 border transition-all duration-300 ${
                isCritical
                  ? 'border-[#EF4444]/60 bg-[#11131d]/90 glow-crimson'
                  : isAttention
                  ? 'border-[#0ea5e9]/50 bg-[#1d1f2a]/80'
                  : 'border-[#272935]'
              }`}
            >
              <div className="flex items-start justify-between gap-3 mb-4">
                <div>
                  <div className="flex items-center gap-2">
                    <span className="text-xs font-mono font-bold text-[#c0c1ff]">{prd.id}</span>
                    <span className="px-2 py-0.5 text-[10px] font-mono rounded bg-[#272935] text-[#bec8d2]">
                      {prd.category}
                    </span>
                  </div>
                  <h3 className="text-base font-bold text-[#e1e1f1] font-sans mt-1">{prd.component}</h3>
                </div>

                <span
                  className={`px-2.5 py-1 text-[10px] font-mono font-bold rounded uppercase border flex items-center gap-1 ${
                    isCritical
                      ? 'bg-[#EF4444]/20 text-[#ffb4ab] border-[#EF4444]/50'
                      : isAttention
                      ? 'bg-[#0ea5e9]/20 text-[#89ceff] border-[#0ea5e9]/40'
                      : 'bg-[#00b17b]/20 text-[#4edea3] border-[#00b17b]/40'
                  }`}
                >
                  {isAttention && <AlertTriangle className="w-3 h-3 text-[#89ceff]" />}
                  {!isAttention && !isCritical && <ShieldCheck className="w-3 h-3 text-[#4edea3]" />}
                  <span>{prd.status}</span>
                </span>
              </div>

              {/* Risk Score Progress Bar */}
              <div className="space-y-2 mb-4">
                <div className="flex justify-between text-xs font-mono">
                  <span className="text-[#bec8d2]/70 uppercase text-[10px]">Anomaly Risk Index</span>
                  <span className={`font-bold ${prd.riskScore > 50 ? 'text-[#89ceff]' : 'text-[#4edea3]'}`}>
                    {prd.riskScore}%
                  </span>
                </div>
                <div className="w-full bg-[#272935] h-2 rounded-full overflow-hidden">
                  <div
                    className={`h-full transition-all duration-500 ${
                      prd.riskScore > 70
                        ? 'bg-gradient-to-r from-[#0ea5e9] to-[#EF4444]'
                        : 'bg-gradient-to-r from-[#00b17b] to-[#0ea5e9]'
                    }`}
                    style={{ width: `${prd.riskScore}%` }}
                  />
                </div>
              </div>

              {/* Remaining Useful Life Readout */}
              <div className="bg-[#191b26] p-3 rounded-xl border border-[#272935] flex items-center justify-between text-xs font-mono mb-4">
                <div className="flex items-center gap-2 text-[#bec8d2]/70">
                  <Clock className="w-4 h-4 text-[#89ceff]" />
                  <span>Estimated Useful Life:</span>
                </div>
                <span className="font-bold text-[#e1e1f1]">{prd.estimatedRULHours} Operating Hours</span>
              </div>

              {/* AI Recommendation Box */}
              <div className="p-3.5 rounded-xl bg-[#0ea5e9]/10 border border-[#0ea5e9]/20 text-xs font-sans text-[#e1e1f1] leading-relaxed">
                <span className="font-mono text-[10px] text-[#89ceff] font-bold uppercase block mb-1 flex items-center gap-1">
                  <ArrowRight className="w-3 h-3" />
                  Prescriptive Action Plan:
                </span>
                {prd.recommendation}
              </div>
            </div>
          );
        })}
      </div>
    </div>
  );
};
