import csv
import math

def verify():
    expected_lin = []
    expected_kal = []
    adc_raws = []
    
    # Read Python expected results
    with open('test_vectors_pt100.csv', 'r') as f:
        reader = csv.DictReader(f)
        for row in reader:
            adc_raws.append(int(row['adc_raw']))
            expected_lin.append(int(row['temp_linear_expected']))
            expected_kal.append(int(row['temp_kalman_expected']))
            
    sv_lin = []
    sv_kal = []
    sv_adc = []
    
    # Read SystemVerilog simulated results
    with open('pt100_sv_out.csv', 'r') as f:
        reader = csv.DictReader(f)
        for row in reader:
            sv_adc.append(int(row['adc_raw']))
            sv_lin.append(int(row['sv_temp_linear']))
            sv_kal.append(int(row['sv_temp_kalman']))
            
    # Verification
    if len(expected_lin) != len(sv_lin):
        print(f"Error: Length mismatch. Expected {len(expected_lin)}, got {len(sv_lin)}")
        return
        
    mse_lin = 0.0
    mse_kal = 0.0
    max_err_kal = 0
    
    for i in range(len(expected_lin)):
        err_lin = expected_lin[i] - sv_lin[i]
        err_kal = expected_kal[i] - sv_kal[i]
        
        mse_lin += err_lin**2
        mse_kal += err_kal**2
        
        if abs(err_kal) > max_err_kal:
            max_err_kal = abs(err_kal)
            
        if abs(err_kal) > 2: # Tolerance in Q8.8 due to python vs sv precision diff
            print(f"Mismatch at index {i}: ADC={adc_raws[i]} | Expected Kal={expected_kal[i]}, SV Kal={sv_kal[i]}")
            
    mse_lin /= len(expected_lin)
    mse_kal /= len(expected_kal)
    
    print(f"--- PT100 Subsystem Verification Results ---")
    print(f"Total Vectors: {len(expected_lin)}")
    print(f"Linearizer MSE: {mse_lin:.2f} (Q8.8 LSBs squared)")
    print(f"Kalman Filter MSE: {mse_kal:.2f} (Q8.8 LSBs squared)")
    print(f"Max Kalman Error: {max_err_kal} Q8.8 LSBs")
    print("Verification Passed." if max_err_kal <= 2 else "Verification Failed.")

if __name__ == '__main__':
    verify()
