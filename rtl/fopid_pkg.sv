//=============================================================================
// fopid_pkg.sv — Paquete global para el controlador FOPID
//
// Proyecto : Caudalímetro Híbrido Difuso-FOPID Embebido en FPGA
// Target   : Intel MAX 10 (10M08SCE144C8G) · 50 MHz
//
// Descripción:
//   Define las constantes, coeficientes de los filtros IIR (Oustaloup),
//   y parámetros para la aritmética del FOPID en punto fijo.
//=============================================================================

package fopid_pkg;

  // Ancho de datos y aritmética del FOPID (Q8.8)
  localparam int FOPID_DATA_WIDTH = 16;
  
  // Ancho de coeficientes de ganancias e IIR (Q8.16)
  localparam int FOPID_COEFF_WIDTH = 24;

  // Ganancias Base Sintonizadas Experimentalmente (Q8.16)
  // Kp = 52.39 -> 52.39 * 65536 = 3433431 = 24'h3463D7
  // Ki = 17.70 -> 17.70 * 65536 = 1159987 = 24'h11B333
  // Kd = 0.00  -> 0.00 * 65536 = 0 = 24'h000000
  localparam logic signed [FOPID_COEFF_WIDTH-1:0] KP_BASE = 24'sh3463D7;
  localparam logic signed [FOPID_COEFF_WIDTH-1:0] KI_BASE = 24'sh11B333;
  localparam logic signed [FOPID_COEFF_WIDTH-1:0] KD_BASE = 24'sh000000;



endpackage : fopid_pkg
