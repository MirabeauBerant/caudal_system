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

  // Ganancias Base Sintonizadas (Q8.16)
  // Kp = 6.25 -> 6.25 * 65536 = 409600 = 24'h64000
  //   u_p(escalon 2048 Q8.8) = 12800 < 25600: proporcional NO satura -> elimina el
  //   modo bang-bang (KP=52.39 saturaba u_p para error > ~488 Q8.8 y provocaba
  //   ciclo limite en SP=5 L/min).
  // Ki = 2.22 -> 2.22 * 65536 = 145408 = 24'h23800  (escalado 8x junto a Kp,
  //   preserva el reset time Ti = Kp/Ki).
  // Kd = 0.00  -> 0.00 * 65536 = 0 = 24'h000000
  localparam logic signed [FOPID_COEFF_WIDTH-1:0] KP_BASE = 24'sh64000;
  localparam logic signed [FOPID_COEFF_WIDTH-1:0] KI_BASE = 24'sh23800;
  localparam logic signed [FOPID_COEFF_WIDTH-1:0] KD_BASE = 24'sh000000;



endpackage : fopid_pkg
