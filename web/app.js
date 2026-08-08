import { initializeApp } from "https://www.gstatic.com/firebasejs/10.8.0/firebase-app.js";
import { getDatabase, ref, onValue, set } from "https://www.gstatic.com/firebasejs/10.8.0/firebase-database.js";

const firebaseConfig = { databaseURL: "https://caudalimetro-tesis-553d4-default-rtdb.firebaseio.com/" };
const app = initializeApp(firebaseConfig);
const db = getDatabase(app);
const METER_ID = "meter_01";

// ==========================================
// DOM ELEMENTS
// ==========================================
const sidePulse = document.getElementById('sidebar-pulse');
const sideStatus = document.getElementById('sidebar-status-text');
const topFlow = document.getElementById('top-val-flow');
const topTemp = document.getElementById('top-val-temp');
const topMode = document.getElementById('top-val-mode');
const clockEl = document.getElementById('system-clock');
const btnEstop = document.getElementById('btn-estop');

const valRegime = document.getElementById('val-regime');
const valReynolds = document.getElementById('val-reynolds');
const valVelocity = document.getElementById('val-velocity');
const valFriction = document.getElementById('val-friction');
const valPressdrop = document.getElementById('val-pressdrop');
const valDensity = document.getElementById('val-density');

const valVolM3 = document.getElementById('val-vol-m3');
const valVol = document.getElementById('val-vol');
const valDailyProj = document.getElementById('val-daily-proj');

const spDisplay = document.getElementById('setpoint-display-value');
const spRange = document.getElementById('setpoint-range');
const spInput = document.getElementById('setpoint-input');
const btnSync = document.getElementById('btn-sync-setpoint');
const btnModeSmart = document.getElementById('btn-mode-smart');
const btnModeMin = document.getElementById('btn-mode-min');
const valPwm = document.getElementById('val-pwm');
const valGain = document.getElementById('val-gain');
const valKp = document.getElementById('val-kp');
const valKi = document.getElementById('val-ki');

const logsContainer = document.getElementById('system-logs-container');
const logCountEl = document.getElementById('log-count');

// ==========================================
// LOGS LOGIC
// ==========================================
let logs = [];
let lastErrorState = "OK";
function addLog(msg, severity = 'info') {
    const timeStr = new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit', second: '2-digit' });
    logs.unshift({ time: timeStr, msg, severity });
    if (logs.length > 100) logs.pop();
    if (logCountEl) logCountEl.textContent = logs.length + " Eventos";
    
    logsContainer.innerHTML = '';
    logs.forEach(log => {
        const div = document.createElement('div');
        div.className = `log-item severity-${log.severity}`;
        div.innerHTML = `<div class="log-header"><span>${log.severity.toUpperCase()}</span><span>${log.time}</span></div><div class="log-msg">${log.msg}</div>`;
        logsContainer.appendChild(div);
    });
}
addLog("UI Mission Control Inicializada", "info");

setInterval(() => {
    if(clockEl) clockEl.textContent = new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit', second: '2-digit' });
}, 1000);

// ==========================================
// CHARTS SETUP
// ==========================================
// ESTILO MATLAB / SIMULINK SCOPE AESTHETIC (WITH VISUAL WEIGHT)
// ==========================================
const commonZoomConfig = { pan: { enabled: true, mode: 'x' }, zoom: { wheel: { enabled: true }, pinch: { enabled: true }, mode: 'x' } };
const gridOpts = { color: 'rgba(255, 255, 255, 0.15)', drawBorder: false, borderDash: [2, 2] };
const fontOpts = { family: 'Outfit', color: '#94a3b8' };

const ctxFlow = document.getElementById('flowChart').getContext('2d');
let gradFlow = ctxFlow.createLinearGradient(0, 0, 0, 400);
gradFlow.addColorStop(0, 'rgba(14, 165, 233, 0.25)');
gradFlow.addColorStop(1, 'rgba(14, 165, 233, 0.0)');

const flowChart = new Chart(ctxFlow, {
    type: 'line',
    data: {
        labels: [],
        datasets: [
            { label: 'Caudal PV (L/min)', data: [], borderColor: '#0ea5e9', backgroundColor: gradFlow, fill: true, borderWidth: 2, tension: 0, pointRadius: 0 },
            { label: 'Setpoint SP', data: [], borderColor: '#eab308', borderDash: [4, 4], fill: false, borderWidth: 1.5, tension: 0, pointRadius: 0 }
        ]
    },
    options: {
        responsive: true, maintainAspectRatio: false,
        animation: { duration: 400, easing: 'linear' },
        plugins: { legend: { display: false }, zoom: commonZoomConfig },
        scales: { 
            x: { grid: gridOpts, ticks: Object.assign({}, fontOpts, { maxTicksLimit: 10 }) }, 
            y: { min: 0, grid: gridOpts, ticks: {color:'#0ea5e9'} } 
        }
    }
});

const ctxTemp = document.getElementById('tempChart').getContext('2d');
let gradTemp = ctxTemp.createLinearGradient(0, 0, 0, 400);
gradTemp.addColorStop(0, 'rgba(249, 115, 22, 0.25)');
gradTemp.addColorStop(1, 'rgba(249, 115, 22, 0.0)');

const tempChart = new Chart(ctxTemp, {
    type: 'line',
    data: { 
        labels: [], 
        datasets: [{ label: 'Temp PV (°C)', data: [], borderColor: '#f97316', backgroundColor: gradTemp, fill: true, borderWidth: 2, tension: 0, pointRadius: 0 }] 
    },
    options: { 
        responsive: true, maintainAspectRatio: false, 
        animation: { duration: 400, easing: 'linear' },
        plugins: { legend: { display: false }, zoom: commonZoomConfig }, 
        scales: { 
            x: { grid: gridOpts, ticks: Object.assign({}, fontOpts, { maxTicksLimit: 10 }) }, 
            y: { grid: gridOpts, ticks: {color:'#f97316'} } 
        } 
    }
});

const ctxAnalytics = document.getElementById('analyticsChart').getContext('2d');
const analyticsChart = new Chart(ctxAnalytics, {
    type: 'line',
    data: { 
        labels: [], 
        datasets: [{ 
            label: 'Volumen Acumulado (L)', 
            data: [], 
            borderColor: '#8b5cf6', 
            backgroundColor: 'rgba(139, 92, 246, 0.2)', 
            fill: true,
            tension: 0,
            borderWidth: 2,
            pointRadius: 0
        }] 
    },
    options: {
        responsive: true,
        maintainAspectRatio: false,
        animation: {
            duration: 400,
            easing: 'linear'
        },
        plugins: { 
            legend: { labels: { color: fontOpts.color, font: { family: fontOpts.family } } },
            zoom: commonZoomConfig
        },
        scales: {
            x: { grid: gridOpts, ticks: { color: fontOpts.color, font: { family: fontOpts.family }, maxTicksLimit: 10 } },
            y: { min: 0, grid: gridOpts, ticks: { color: fontOpts.color, font: { family: fontOpts.family } } }
        }
    }
});

document.getElementById('btn-reset-flow-zoom').addEventListener('click', () => flowChart.resetZoom());
document.getElementById('btn-reset-temp-zoom').addEventListener('click', () => tempChart.resetZoom());
document.getElementById('btn-reset-analytics-zoom').addEventListener('click', () => analyticsChart.resetZoom());

// ==========================================
// FIREBASE SYNC & LOGIC (BIDIRECTIONAL)
// ==========================================
let currentSetpoint = 0;

// Listen to Control Node
onValue(ref(db, `meters/${METER_ID}/control`), (snapshot) => {
    const ctrl = snapshot.val();
    if(!ctrl) return;
    
    // Sincronizar UI del Setpoint
    if (ctrl.setpoint !== undefined) {
        currentSetpoint = parseFloat(ctrl.setpoint);
        if(spInput && document.activeElement !== spInput) spInput.value = currentSetpoint;
        if(spDisplay) spDisplay.textContent = currentSetpoint.toFixed(2);
    }
    
    // Sincronizar UI del Modo Operativo
    if (ctrl.mode === 'smart') {
        if(btnModeSmart) btnModeSmart.classList.add('active');
        if(btnModeMin) btnModeMin.classList.remove('active');
    } else if (ctrl.mode === 'minimo') {
        if(btnModeMin) btnModeMin.classList.add('active');
        if(btnModeSmart) btnModeSmart.classList.remove('active');
    }
});

function updateSetpointUI(val) {
    const v = parseFloat(val).toFixed(2);
    spDisplay.textContent = v;
    spRange.value = v;
    spInput.value = v;
    currentSetpoint = v;
}

spRange.addEventListener('input', (e) => updateSetpointUI(e.target.value));
btnSync.addEventListener('click', () => {
    const v = parseFloat(spInput.value);
    if(v>=0 && v<=15) {
        updateSetpointUI(v);
        set(ref(db, `meters/${METER_ID}/control/setpoint`), v);
        addLog(`Setpoint ajustado a ${v} L/min`, "info");
    }
});
btnModeSmart.addEventListener('click', () => {
    btnModeMin.classList.remove('active'); btnModeSmart.classList.add('active');
    set(ref(db, `meters/${METER_ID}/control/mode`), 'smart');
    addLog("Modo Operativo: SMART AUTO", "info");
});
btnModeMin.addEventListener('click', () => {
    btnModeSmart.classList.remove('active'); btnModeMin.classList.add('active');
    set(ref(db, `meters/${METER_ID}/control/mode`), 'minimo');
    addLog("Modo Operativo: CIERRE FORZADO", "warning");
});

btnEstop.addEventListener('click', () => {
    updateSetpointUI(0);
    btnModeSmart.classList.remove('active'); btnModeMin.classList.add('active');
    set(ref(db, `meters/${METER_ID}/control`), { setpoint: 0.0, mode: 'minimo', updated_at: Date.now() });
    addLog("EMERGENCY STOP (Setpoint 0, Cierre Válvula)", "critical");
});

onValue(ref(db, `meters/${METER_ID}/telemetry`), (snapshot) => {
    const data = snapshot.val();
    if(!data) return;
    
    // Topbar
    const fFlow = data.flow_lmin !== undefined ? parseFloat(data.flow_lmin) : 0;
    const fTemp = data.temperature !== undefined ? parseFloat(data.temperature) : 0;
    const fVol = data.volume !== undefined ? parseFloat(data.volume) : 0;
    topFlow.textContent = fFlow.toFixed(2) + " L/min";
    topTemp.textContent = fTemp.toFixed(1) + " °C";
    
    // Status
    const errState = data.error_state || "OK";
    if(errState !== lastErrorState) {
        let sev = "info";
        if (errState.includes("ALERT") || errState.includes("EMERGENCY")) sev = "critical";
        else if (errState.includes("WARN")) sev = "warning";
        addLog(errState !== "OK" ? `Hardware: ${errState}` : "Sistema OK", sev);
        lastErrorState = errState;
    }
    
    if (errState.includes("ALERT")) { sidePulse.style.background = '#ef4444'; sidePulse.style.boxShadow = '0 0 8px #ef4444'; sideStatus.textContent = errState; sideStatus.style.color = '#ef4444'; topMode.textContent = "ALARM"; }
    else if (errState.includes("WARN")) { sidePulse.style.background = '#f97316'; sidePulse.style.boxShadow = '0 0 8px #f97316'; sideStatus.textContent = errState; sideStatus.style.color = '#f97316'; topMode.textContent = "WARN"; }
    else { sidePulse.style.background = '#10b981'; sidePulse.style.boxShadow = '0 0 8px #10b981'; sideStatus.textContent = "IoT Link Active"; sideStatus.style.color = '#10b981'; topMode.textContent = "SMART"; }

    // Derivados
    if(data.volume !== undefined) {
        valVol.textContent = parseFloat(data.volume).toFixed(1) + " L";
        valVolM3.innerHTML = (data.volume / 1000).toFixed(4) + " <small>m³</small>";
        valDailyProj.innerHTML = ((data.volume/1000) * 1.5).toFixed(3) + " <small>m³/d</small>"; // Fake proj for visual
    }
    
    if(data.reynolds !== undefined) valReynolds.textContent = parseFloat(data.reynolds).toFixed(0);
    if(data.velocity !== undefined) valVelocity.textContent = parseFloat(data.velocity).toFixed(2) + " m/s";
    if(data.friction_factor !== undefined) valFriction.textContent = parseFloat(data.friction_factor).toFixed(4);
    if(data.pressure_drop !== undefined) valPressdrop.textContent = parseFloat(data.pressure_drop).toFixed(1) + " Pa/m";
    if(data.density !== undefined) valDensity.textContent = parseFloat(data.density).toFixed(1) + " kg/m³";

    if(data.reynolds) {
        if(data.reynolds < 2300) { valRegime.textContent = 'LAMINAR'; valRegime.className = 'deriv-value badge badge-laminar'; }
        else if(data.reynolds < 4000) { valRegime.textContent = 'TRANSICIÓN'; valRegime.className = 'deriv-value badge badge-transitional'; }
        else { valRegime.textContent = 'TURBULENTO'; valRegime.className = 'deriv-value badge badge-turbulent'; }
    }

    // Fuzzy & PID
    if(data.flow_lmin < 0.05) {
        valPwm.textContent = "0 %";
        valGain.textContent = "0.00";
        valKp.textContent = "0.00";
        valKi.textContent = "0.00";
    } else {
        if(data.u_control !== undefined) valPwm.textContent = parseFloat(data.u_control).toFixed(1) + " %";
        if(data.kp !== undefined) valKp.textContent = parseFloat(data.kp).toFixed(3);
        if(data.ki !== undefined) valKi.textContent = parseFloat(data.ki).toFixed(3);
        if(data.kd !== undefined) valGain.textContent = parseFloat(data.kd).toFixed(3);
    }

    // Chart Append
    const timeStr = new Date().toLocaleTimeString('es-ES', { hour: '2-digit', minute: '2-digit', second: '2-digit' });
    
    // Auto-Scaling Dinámico Rango Estricto +1 (Zoom Extremo)
    let currentFlowMax = Math.max(fFlow, currentSetpoint);
    flowChart.options.scales.y.max = Math.max(1, Math.ceil(currentFlowMax) + 1);

    flowChart.data.labels.push(timeStr);
    flowChart.data.datasets[0].data.push(fFlow);
    flowChart.data.datasets[1].data.push(currentSetpoint);
    if(flowChart.data.labels.length > 50) { flowChart.data.labels.shift(); flowChart.data.datasets[0].data.shift(); flowChart.data.datasets[1].data.shift(); }
    flowChart.update('active');

    tempChart.options.scales.y.max = Math.ceil(fTemp) + 1;
    tempChart.options.scales.y.min = Math.floor(fTemp) - 1;

    tempChart.data.labels.push(timeStr);
    tempChart.data.datasets[0].data.push(fTemp);
    if(tempChart.data.labels.length > 50) { tempChart.data.labels.shift(); tempChart.data.datasets[0].data.shift(); }
    tempChart.update('active');

    // Update Analytics Volume Trend
    analyticsChart.data.labels.push(timeStr);
    analyticsChart.data.datasets[0].data.push(fVol);
    if(analyticsChart.data.labels.length > 300) { analyticsChart.data.labels.shift(); analyticsChart.data.datasets[0].data.shift(); }
    analyticsChart.update('none');
});
