// Auto-generated FOPID coefficients - DO NOT EDIT
// lambda=0.7, mu=0.4, N=3, Ts=1.0s
// wb=0.001, wh=100.0 rad/s

package fopid_coeffs_pkg;

  // INT IIR coefficients (Q8.16, 24-bit signed)
  // Order: 7
  localparam logic signed [23:0] COEFF_B_INT [0:7] = '{24'sh009F00, 24'shFF0C7B, 24'shFF4D40, 24'sh018008, 24'shFFFEDC, 24'shFF6017, 24'sh001DBD, 24'sh000A8D};
  localparam logic signed [23:0] COEFF_A_INT [0:6] = '{24'shFD1854, 24'sh01E5A6, 24'sh01B780, 24'shFDA1BE, 24'sh006B6B, 24'sh0057C1, 24'shFFE59D};
  // B_float: [np.float64(0.62110118), np.float64(-0.95125443), np.float64(-0.69824379), np.float64(1.50012444), np.float64(-0.00445458), np.float64(-0.62464603), np.float64(0.11617007), np.float64(0.04121275)]
  // A_float: [np.float64(1.0), np.float64(-2.90497367), np.float64(1.89706117), np.float64(1.71680236), np.float64(-2.36819073), np.float64(0.41959482), np.float64(0.34278369), np.float64(-0.10307757)]

  // DIF IIR coefficients (Q8.16, 24-bit signed)
  // Order: 7
  localparam logic signed [23:0] COEFF_B_DIF [0:7] = '{24'sh0150EF, 24'shFC8F74, 24'sh0172E2, 24'sh02EC9B, 24'shFD55B4, 24'shFFF328, 24'sh00948C, 24'shFFE2B8};
  localparam logic signed [23:0] COEFF_A_DIF [0:6] = '{24'shFE2C08, 24'shFF5EF1, 24'sh02960F, 24'shFF6852, 24'shFF1C1F, 24'sh005433, 24'sh000654};
  // B_float: [np.float64(1.31615042), np.float64(-3.43962956), np.float64(1.44875927), np.float64(2.92423967), np.float64(-2.66522763), np.float64(-0.05017659), np.float64(0.58026086), np.float64(-0.1143761)]
  // A_float: [np.float64(1.0), np.float64(-1.828003), np.float64(-0.62912977), np.float64(2.58616115), np.float64(-0.5924925), np.float64(-0.89015497), np.float64(0.32890557), np.float64(0.02471882)]

endpackage : fopid_coeffs_pkg
