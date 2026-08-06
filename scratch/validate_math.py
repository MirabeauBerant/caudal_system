import math

D_PIPE = 0.015       # 15 mm
EPS_PIPE = 1.5e-6    # 0.0015 mm

def calculate_density(temp_c):
    if temp_c < 0: temp_c = 0
    if temp_c > 100: temp_c = 100
    num = ((temp_c - 3.98) ** 2) * (temp_c + 283.0)
    den = 508929.0 * (temp_c + 68.1)
    return 1000.0 * (1.0 - (num / den))

def calculate_dynamic_viscosity(temp_c):
    T_k = temp_c + 273.15
    A = 2.414e-5
    B = 247.8
    C = 140.0
    return A * (10 ** (B / (T_k - C)))

def compute_derivatives(flow_lmin, temp_c):
    density = calculate_density(temp_c)
    dynamic_visc = calculate_dynamic_viscosity(temp_c)
    kinematic_visc = dynamic_visc / density
    
    A_pipe = math.pi * (D_PIPE ** 2) / 4.0
    Q_m3s = (flow_lmin / 60.0) / 1000.0
    velocity = Q_m3s / A_pipe if flow_lmin > 0 else 0.0
    
    reynolds = (velocity * D_PIPE) / kinematic_visc if velocity > 0 else 0.0
    
    if reynolds <= 0:
        friction_factor = 0.0
    elif reynolds < 2300:
        friction_factor = 64.0 / reynolds
    else:
        term1 = ((EPS_PIPE / D_PIPE) / 3.7) ** 1.11
        term2 = 6.9 / reynolds
        inv_sqrt_f = -1.8 * math.log10(term1 + term2)
        friction_factor = (1.0 / inv_sqrt_f) ** 2
        
    pressure_drop = friction_factor * (density * (velocity ** 2)) / (2.0 * D_PIPE)
    
    return {
        "density": density,
        "dynamic_visc": dynamic_visc,
        "kinematic_visc": kinematic_visc,
        "velocity": velocity,
        "reynolds": reynolds,
        "friction_factor": friction_factor,
        "pressure_drop": pressure_drop
    }
