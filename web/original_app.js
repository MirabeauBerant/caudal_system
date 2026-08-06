// ==========================================================================
// Controlador JS (Firebase SDK Modular) - Caudalímetro Inteligente
// ==========================================================================

import { initializeApp } from "https://www.gstatic.com/firebasejs/10.8.0/firebase-app.js";
import { getDatabase, ref, onValue, set } from "https://www.gstatic.com/firebasejs/10.8.0/firebase-database.js";

// Configuración de Firebase (Se auto-detecta si se despliega en Firebase Hosting)
const firebaseConfig = {
    databaseURL: "https://caudalimetro-tesis-553d4-default-rtdb.firebaseio.com/"
};

// Inicializar Firebase
const app = initializeApp(firebaseConfig);
const db = getDatabase(app);
const METER_ID = "meter_01";

// Referencias del DOM
const statusText = document.getElementById('status-text');
const statusPulse = document.querySelector('.pulse-dot');

const valFlow = document.getElementById('val-flow');
const valTemp = document.getElementById('val-temp');
const valVol = document.getElementById('val-vol');
const valVolM3 = document.getElementById('val-vol-m3');
const waterFlow = document.getElementById('water-flow-animation');
const tempBarFill = document.getElementById('temp-bar-fill');

const valveIndicator = document.getElementById('valve-indicator');
const valveIcon = document.getElementById('valve-icon');
const valveStatusText = document.getElementById('valve-status-text');
const btnValveToggle = document.getElementById('btn-valve-toggle');

// Parámetros derivados
const valRegime = document.getElementById('val-regime');
const valReynolds = document.getElementById('val-reynolds');
const valVelocity = document.getElementById('val-velocity');
const valFriction = document.getElementById('val-friction');
const valPressDrop = document.getElementById('val-pressdrop');
const valDensity = document.getElementById('val-density');
const valKinVisc = document.getElementById('val-kinvisc');
const valDynVisc = document.getElementById('val-dynvisc');

// Cards para aplicar estilos de error
const cardFlow = document.getElementById('card-flow');
const cardTemp = document.getElementById('card-temp');

let isValveOpen = true;

// Configuración del gráfico en tiempo real
const ctx = document.getElementById('realtimeChart').getContext('2d');

const flowGradient = ctx.createLinearGradient(0, 0, 0, 300);
flowGradient.addColorStop(0, 'rgba(56, 189, 248, 0.4)');
flowGradient.addColorStop(1, 'rgba(56, 189, 248, 0.0)');

const tempGradient = ctx.createLinearGradient(0, 0, 0, 300);
tempGradient.addColorStop(0, 'rgba(249, 115, 22, 0.4)');
tempGradient.addColorStop(1, 'rgba(249, 115, 22, 0.0)');

const chart = new Chart(ctx, {
    type: 'line',
    data: {
        labels: [],
        datasets: [
            {
                label: 'Caudal (L/min)',
                data: [],
                borderColor: '#38bdf8',
                backgroundColor: flowGradient,
                fill: true,
                borderWidth: 2,
                yAxisID: 'y-flow',
                tension: 0.3,
                pointRadius: 0
            },
            {
                label: 'Temperatura (°C)',
                data: [],
                borderColor: '#f97316',
                backgroundColor: tempGradient,
                fill: true,
                borderWidth: 2,
                yAxisID: 'y-temp',
                tension: 0.3,
                pointRadius: 0
            }
        ]
    },
    options: {
        responsive: true,
        maintainAspectRatio: false,
        plugins: {
            legend: {
                labels: { color: '#f8fafc', font: { family: 'Outfit' } }
            }
        },
        scales: {
            x: {
                grid: { color: 'rgba(255, 255, 255, 0.05)' },
                ticks: { color: '#94a3b8', font: { family: 'Outfit' } }
            },
            'y-flow': {
                type: 'linear',
                position: 'left',
                min: 0,
                max: 30,
                grid: { color: 'rgba(255, 255, 255, 0.05)' },
                ticks: { color: '#38bdf8', font: { family: 'Outfit' } },
                title: { display: true, text: 'L/min', color: '#38bdf8', font: { family: 'Outfit' } }
            },
            'y-temp': {
                type: 'linear',
                position: 'right',
                min: 0,
                max: 40,
                grid: { drawOnChartArea: false },
                ticks: { color: '#f97316', font: { family: 'Outfit' } },
                title: { display: true, text: '°C', color: '#f97316', font: { family: 'Outfit' } }
            }
        }
    }
});

function addChartData(timestamp, flow, temp) {
    chart.data.labels.push(timestamp);
    chart.data.datasets[0].data.push(flow);
    chart.data.datasets[1].data.push(temp);
    
    if (chart.data.labels.length > 60) {
        chart.data.labels.shift();
        chart.data.datasets[0].data.shift();
        chart.data.datasets[1].data.shift();
    }
    chart.update('none');
}

// Actualizar estado de la válvula en la UI
function updateValveUI(open) {
    isValveOpen = open;
    if (open) {
        valveIcon.textContent = '🟢';
        valveStatusText.textContent = 'VÁLVULA ABIERTA';
        valveStatusText.className = 'valve-open';
        btnValveToggle.textContent = 'CERRAR VÁLVULA';
        btnValveToggle.style.borderColor = 'rgba(239, 68, 68, 0.3)';
    } else {
        valveIcon.textContent = '🔴';
        valveStatusText.textContent = 'VÁLVULA CERRADA';
        valveStatusText.className = 'valve-closed';
        btnValveToggle.textContent = 'ABRIR VÁLVULA';
        btnValveToggle.style.borderColor = 'rgba(16, 185, 129, 0.3)';
    }
}

// Toggle válvula escribiendo en Firebase
btnValveToggle.addEventListener('click', async () => {
    const nextState = !isValveOpen;
    try {
        await set(ref(db, `meters/${METER_ID}/control/valve`), nextState);
    } catch (err) {
        console.error("Fallo al escribir control de válvula en Firebase:", err);
    }
});

// Escuchar cambios en la telemetría en Firebase RTDB
const telemetryRef = ref(db, `meters/${METER_ID}/telemetry`);
onValue(telemetryRef, (snapshot) => {
    const data = snapshot.val();
    if (!data) return;
    
    // 1. Estado de Conexión
    statusText.textContent = "FIREBASE SYNC";
    statusPulse.style.backgroundColor = '#10b981';
    statusPulse.style.boxShadow = '0 0 8px #10b981';
    
    // 2. Valores Principales
    valFlow.textContent = data.flow_lmin.toFixed(2);
    valTemp.textContent = data.temperature.toFixed(1);
    valVol.textContent = data.volume.toFixed(3);
    valVolM3.textContent = (data.volume / 1000.0).toFixed(6) + ' m³';
    
    // 3. Animaciones
    const flowPercent = Math.min((data.flow_lmin / 30.0) * 100, 100);
    waterFlow.style.width = flowPercent + '%';
    
    const tempPercent = Math.min((data.temperature / 40.0) * 100, 100);
    tempBarFill.style.width = tempPercent + '%';
    
    // 4. Alarmas
    if (data.error_state === "ALERT_OVERFLOW") {
        statusText.textContent = "ALERTA: SOBREFLUJO";
        statusPulse.style.backgroundColor = '#ef4444';
        statusPulse.style.boxShadow = '0 0 8px #ef4444';
        cardFlow.classList.add('state-alert');
    } else if (data.error_state === "WARN_FREEZE") {
        statusText.textContent = "WARN: CONGELACIÓN";
        statusPulse.style.backgroundColor = '#f97316';
        statusPulse.style.boxShadow = '0 0 8px #f97316';
        cardTemp.classList.add('state-warn');
    } else {
        cardFlow.classList.remove('state-alert');
        cardTemp.classList.remove('state-warn');
    }
    
    // 5. Parámetros Derivados
    valReynolds.textContent = data.reynolds.toLocaleString('de-DE', { maximumFractionDigits: 1 });
    valVelocity.textContent = data.velocity.toFixed(3) + ' m/s';
    valFriction.textContent = data.friction_factor.toFixed(5);
    valPressDrop.textContent = data.pressure_drop.toFixed(2) + ' Pa/m';
    valDensity.textContent = data.density.toFixed(2) + ' kg/m³';
    valKinVisc.textContent = data.kinematic_visc.toExponential(3) + ' m²/s';
    valDynVisc.textContent = data.dynamic_visc.toExponential(3) + ' Pa·s';
    
    // Régimen de flujo
    if (data.reynolds < 2300) {
        valRegime.textContent = 'LAMINAR';
        valRegime.className = 'deriv-value badge badge-laminar';
    } else if (data.reynolds < 4000) {
        valRegime.textContent = 'TRANSICIÓN';
        valRegime.className = 'deriv-value badge badge-transitional';
    } else {
        valRegime.textContent = 'TURBULENTO';
        valRegime.className = 'deriv-value badge badge-turbulent';
    }
    
    // 6. Actualizar Gráfico
    const timeStr = new Date().toLocaleTimeString('es-ES', { hour: '2-digit', minute: '2-digit', second: '2-digit' });
    addChartData(timeStr, data.flow_lmin, data.temperature);
});

// Escuchar cambios en la válvula (estado del control)
const controlRef = ref(db, `meters/${METER_ID}/control/valve`);
onValue(controlRef, (snapshot) => {
    const valveState = snapshot.val();
    if (valveState !== null) {
        updateValveUI(valveState);
    }
});
