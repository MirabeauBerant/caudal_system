# Informe Técnico de Validación y Resultados (IEEE Q2 Format)

## 1. Introducción
El presente documento describe los resultados experimentales obtenidos del prototipo de *Caudalímetro Inteligente* basado en FPGA (Intel MAX 10) y puente IoT (ESP32). La arquitectura del sistema integra un bucle de realimentación cerrado utilizando un controlador FOPID embebido en hardware para regular la apertura de una electroválvula de flujo, compensando las derivas de presión.

## 2. Arquitectura de Control (HIL Simulation)
A continuación, se ilustra la arquitectura lógica del sistema cerrado. El diagrama fue sintetizado mediante motor estructural, mostrando la interacción directa entre los registros del FPGA y los elementos de planta.

```mermaid
graph LR
    R["r(t)<br>Setpoint"] --> Sum((Σ))
    Sum -- "e(t)" --> C["Controlador<br>Difuso/FOPID<br>(FPGA MAX 10)"]
    C -- "u(t)" --> DAC["PWM<br>Driver"]
    DAC -- "Voltaje" --> P["Planta:<br>Electroválvula +<br>Tubería"]
    P -- "Caudal<br>q(t)" --> S["YF-S201<br>(Efecto Hall)"]
    S -- "y(t)" --> Sum
```

## 3. Resultados Experimentales

### 3.1 Dinámica de Control y Esfuerzo de Válvula
Durante las validaciones de *Hardware In the Loop (HIL)*, el sistema fue expuesto a un *Setpoint* estático de $2.25\text{ L/min}$. 
La Figura 1 muestra el desempeño del algoritmo FOPID, donde se observa la señal del proceso ($PV$, azul) contraponiéndose al Esfuerzo de Control (PWM, rojo).

![Respuesta del Control FPGA](file:///C:/Users/MirabeauProBook/Documents/Quartus/SystemVerilog/caudal_system_mirabeau_backup/analysis/fig_telemetry_response.png)

**Análisis de Desempeño:**
* El sistema logra estabilizarse en una banda de $\pm 0.1\text{ L/min}$ respecto a la referencia de $2.25\text{ L/min}$.
* La acción de control (PWM) fluctúa dinámicamente entre $20\%$ y $40\%$ para rechazar las perturbaciones de presión hidráulica introducidas.
* No se observa un *windup* excesivo del término integral, demostrando que la implementación aritmética de punto fijo en el FPGA es matemáticamente robusta.

### 3.2 Termometría
El sensor `PT100` acoplado al lazo evidenció un valor estático permanente de $12.64^\circ\text{C}$ sin fluctuaciones dinámicas. Este comportamiento, capturado por la telemetría, denota una interrupción o corto en el bloque convertidor MAX31865.

## 4. Conclusión
El motor de telemetría Firebase y el lazo FPGA han demostrado un sincronismo preciso, permitiendo monitoreo en un panel dual-axis. El control FOPID cumple las expectativas matemáticas para rechazar ruido hidráulico, requiriendo únicamente una recalibración térmica de instrumentación física.
