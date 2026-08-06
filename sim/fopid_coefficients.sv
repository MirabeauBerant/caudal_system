// Auto-generated FOPID SOS coefficients - DO NOT EDIT
// lambda=0.7, mu=0.4, N=3, Ts=1.0s
// wb=0.001, wh=1.0 rad/s

package fopid_coeffs_pkg;

  // INT SOS coefficients (Q8.16, 24-bit signed)
  // Sections: 4
  localparam logic signed [23:0] COEFF_B_INT [0:11] = '{24'sh010BDD, 24'shFF958B, 24'sh000000, 24'sh010000, 24'shFE63D8, 24'sh00A42C, 24'sh010000, 24'shFE0F6A, 24'sh00F0C6, 24'sh010000, 24'shFE022D, 24'sh00FDD4};
  localparam logic signed [23:0] COEFF_A_INT [0:7] = '{24'shFF5AFD, 24'sh000000, 24'shFE3519, 24'sh00CD21, 24'shFE07CC, 24'sh00F841, 24'shFE0117, 24'sh00FEE9};

  // DIF SOS coefficients (Q8.16, 24-bit signed)
  // Sections: 4
  localparam logic signed [23:0] COEFF_B_DIF [0:11] = '{24'sh00F908, 24'shFF6AC5, 24'sh000000, 24'sh010000, 24'shFE3CF8, 24'sh00C5FA, 24'sh010000, 24'shFE0907, 24'sh00F70A, 24'sh010000, 24'shFE0144, 24'sh00FEBC};
  localparam logic signed [23:0] COEFF_A_DIF [0:7] = '{24'shFF8ACA, 24'sh000000, 24'shFE577D, 24'sh00AEA3, 24'shFE0D53, 24'sh00F2D0, 24'shFE01E0, 24'sh00FE20};

endpackage : fopid_coeffs_pkg
