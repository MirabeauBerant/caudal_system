import csv
import math
import random

# ADS1115 PT100 Constants
V_OFFSET = 0.144
V_MIN = 0.540
LSB = 0.0001875
OFFSET_COUNTS = int(round((V_OFFSET + V_MIN) / LSB)) # 3648

# Kalman Constants (Q16.16)
Q_FIXED = 3277
R_FIXED = 26214
X0_FIXED = 1638400

def pt100_linearizer(adc_raw):
    raw_corr = adc_raw - OFFSET_COUNTS
    if raw_corr <= 0:
        return 0
    
    scale_num = 1882
    scale_shift = 10
    t_max = 32767

    t_calc = (raw_corr * scale_num) >> scale_shift
    if t_calc >= t_max:
        return t_max
    return t_calc

class KalmanTemp:
    def __init__(self):
        self.r_x = X0_FIXED
        self.r_p = 65536
        
    def step(self, temp_q88):
        z_q1616 = temp_q88 << 8
        p_pred = self.r_p + Q_FIXED
        
        k_num = p_pred << 16
        k_den = p_pred + R_FIXED
        k_gain = int(k_num / k_den)
        
        innovation = z_q1616 - self.r_x
        update_term = (k_gain * innovation)
        
        # In Verilog: arithmetic shift right
        update_term_shifted = update_term >> 16
        if update_term < 0 and update_term % 65536 != 0:
            update_term_shifted += 1 # Python's >> rounds towards negative infinity, Verilog's >>> does too, but let's be careful. Wait, Verilog's `>>>` is arithmetic right shift. Python's `>>` is also arithmetic right shift. They match.
        
        self.r_x = self.r_x + (update_term >> 16)
        
        kp_term = k_gain * p_pred
        self.r_p = p_pred - (kp_term >> 16)
        
        return (self.r_x + 128) >> 8

def generate_test_vectors():
    # Generate temperature profile: 25C -> 80C -> 40C with noise
    random.seed(42)
    
    kalman = KalmanTemp()
    
    with open('test_vectors_pt100.csv', 'w', newline='') as f:
        writer = csv.writer(f)
        writer.writerow(['adc_raw', 'temp_linear_expected', 'temp_kalman_expected'])
        
        for i in range(300):
            if i < 100:
                true_temp = 25.0
            elif i < 200:
                true_temp = 80.0
            else:
                true_temp = 40.0
                
            # Convert true_temp to adc_raw
            # true_temp_q88 = (raw_corr * 1882) >> 10
            # true_temp_q88 = true_temp * 256
            # raw_corr = (true_temp * 256 * 1024) / 1882
            raw_corr_ideal = int((true_temp * 256 * 1024) / 1882)
            adc_ideal = raw_corr_ideal + OFFSET_COUNTS
            
            # Add noise (std dev = 15 counts ~ 0.5 C)
            adc_raw = int(random.gauss(adc_ideal, 15))
            
            # Clip to 16-bit signed
            if adc_raw > 32767: adc_raw = 32767
            if adc_raw < -32768: adc_raw = -32768
            
            temp_linear = pt100_linearizer(adc_raw)
            temp_kalman = kalman.step(temp_linear)
            
            writer.writerow([adc_raw, temp_linear, temp_kalman])

if __name__ == '__main__':
    generate_test_vectors()
    print("Test vectors generated.")
