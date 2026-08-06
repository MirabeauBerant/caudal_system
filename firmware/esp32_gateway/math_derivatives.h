#ifndef MATH_DERIVATIVES_H
#define MATH_DERIVATIVES_H

#include <math.h>

// Parámetros de la tubería
const double D_PIPE = 0.015;       // Diámetro nominal interior en metros (15 mm ~ 1/2")
const double EPS_PIPE = 1.5e-6;    // Rugosidad de tubería de PVC en metros (0.0015 mm)

// Estructura para almacenar los derivados calculados
struct FluidDerivatives {
    double density;            // Densidad (kg/m3)
    double dynamic_visc;       // Viscosidad dinámica (Pa·s)
    double kinematic_visc;     // Viscosidad cinemática (m2/s)
    double velocity;           // Velocidad de flujo (m/s)
    double reynolds;           // Número de Reynolds
    double friction_factor;    // Factor de fricción (Haaland/Laminar)
    double pressure_drop;      // Caída de presión por metro (Pa/m)
};

// Calcula la densidad del agua según Tilton-Taylor
inline double calculate_density(double T_c) {
    // T_c en °C
    if (T_c < 0.0) T_c = 0.0;
    if (T_c > 100.0) T_c = 100.0;
    double num = pow(T_c - 3.98, 2) * (T_c + 283.0);
    double den = 508929.0 * (T_c + 68.1);
    return 1000.0 * (1.0 - (num / den));
}

// Calcula la viscosidad dinámica según ecuación de Vogel
inline double calculate_dynamic_viscosity(double T_c) {
    // T_c en °C -> convertir a Kelvin
    double T_k = T_c + 273.15;
    if (T_k < 273.15) T_k = 273.15;
    double A = 2.414e-5;
    double B = 247.8;
    double C = 140.0;
    return A * pow(10.0, B / (T_k - C));
}

// Realiza todo el cálculo fluidodinámico
inline FluidDerivatives compute_derivatives(double flow_lmin, double temp_c) {
    FluidDerivatives fd;
    
    // 1. Densidad y Viscosidad
    fd.density = calculate_density(temp_c);
    fd.dynamic_visc = calculate_dynamic_viscosity(temp_c);
    fd.kinematic_visc = fd.dynamic_visc / fd.density;
    
    // 2. Velocidad de flujo V = Q / A
    // Q en m3/s = flow_lmin / 60000.0
    // A = pi * D_PIPE^2 / 4
    double A_pipe = M_PI * pow(D_PIPE, 2) / 4.0;
    double Q_m3s = (flow_lmin / 60.0) / 1000.0;
    fd.velocity = (flow_lmin > 0.0) ? (Q_m3s / A_pipe) : 0.0;
    
    // 3. Número de Reynolds
    fd.reynolds = (fd.velocity > 0.0) ? ((fd.velocity * D_PIPE) / fd.kinematic_visc) : 0.0;
    
    // 4. Factor de Fricción
    if (fd.reynolds <= 0.0) {
        fd.friction_factor = 0.0;
    } else if (fd.reynolds < 2300.0) {
        // Régimen laminar
        fd.friction_factor = 64.0 / fd.reynolds;
    } else {
        // Régimen turbulento/transición (Aproximación de Haaland)
        double term1 = pow((EPS_PIPE / D_PIPE) / 3.7, 1.11);
        double term2 = 6.9 / fd.reynolds;
        double inv_sqrt_f = -1.8 * log10(term1 + term2);
        fd.friction_factor = pow(1.0 / inv_sqrt_f, 2);
    }
    
    // 5. Caída de Presión (Darcy-Weisbach: dP/L = f * (rho * V^2) / (2 * D))
    fd.pressure_drop = fd.friction_factor * (fd.density * pow(fd.velocity, 2)) / (2.0 * D_PIPE);
    
    return fd;
}

#endif // MATH_DERIVATIVES_H
