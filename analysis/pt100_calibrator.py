import numpy as np
from scipy import stats

def pt100_calibrate_2point(t1_real, adc1, t2_real, adc2):
    """
    Calibración industrial de 2 puntos para PT100.
    Retorna los parámetros OFFSET_COUNTS y SCALE_NUM para SystemVerilog.
    """
    # 1 LSB = 187.5 uV (ADS1115 PGA=±6.144V)
    # T_Q88 = (ADC - OFFSET) * SCALE_NUM >> 10
    # T_real = T_Q88 / 256.0
    #
    # Resolviendo el sistema:
    # m = (t2_real - t1_real) / (adc2 - adc1) [°C/cuenta]
    # OFFSET = adc1 - t1_real / m
    
    m = (t2_real - t1_real) / (adc2 - adc1)
    offset = adc1 - t1_real / m
    
    # m = SCALE_NUM / (1024 * 256)
    # SCALE_NUM = m * 262144
    scale_num = round(m * 262144)
    
    return round(offset), scale_num

def pt100_calibrate_1point(t_real, adc_actual, current_scale=983):
    """
    Calibración de 1 punto (Offset shift). Útil cuando la pendiente es teóricamente correcta.
    """
    m = current_scale / 262144.0
    offset = adc_actual - t_real / m
    return round(offset)

if __name__ == "__main__":
    print("=== Calibrador PT100 Industrial (FPGA MAX10) ===\n")
    
    print("1. Calibración de 1 Punto (Offset Actual)")
    t_ref = 5.0
    t_leida = 12.6
    # Si la FPGA lee 12.6, significa que el ADC estaba enviando:
    # 12.6 = (ADC - 5333) * 983 / 262144 => ADC = 8693
    adc_actual = 8693
    
    new_offset = pt100_calibrate_1point(t_ref, adc_actual)
    print(f"Temperatura Real : {t_ref} °C")
    print(f"Temperatura FPGA : {t_leida} °C")
    print(f"-> Nuevo OFFSET_COUNTS: {new_offset} (Reemplazar 5333 por {new_offset})\n")
    
    print("2. Calibración de 2 Puntos (Recomendado para precisión GUM)")
    print("Para Cusco (3400m msnm), el agua hierve a ~89 °C.")
    print("Procedimiento:")
    print("  a) Cambiar SW[1:0] a 11 para ver el valor ADC_RAW en el display.")
    print("  b) Hielo fundente (0 °C): Anote el valor ADC_RAW.")
    print("  c) Agua hirviendo (~89 °C): Anote el valor ADC_RAW.")
    print("Ejemplo teórico:")
    
    # Teóricos para 0C (1.00V) y 89C (5.45V)
    adc_0c = 5333 
    adc_89c = 29066 
    
    off, scl = pt100_calibrate_2point(0.0, adc_0c, 89.0, adc_89c)
    print(f"Si ADC(0°C)={adc_0c} y ADC(89°C)={adc_89c}:")
    print(f"-> OFFSET_COUNTS: {off}")
    print(f"-> SCALE_NUM    : {scl}")
