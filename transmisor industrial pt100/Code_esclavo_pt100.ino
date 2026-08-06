// ============================================
// ESCLAVO - TRANSMISOR PT100 CON FILTRO KALMAN
// ============================================

#define PIN_SENSOR A0

// Parámetros de calibración física de tu PT100
const float V_MIN = 0.54;   
const float T_MIN = 0.0;    
const float V_MAX = 4.99;   
const float T_MAX = 181.0;  

unsigned long tiempoAnterior = 0;
const long intervalo = 100; // Envío cada 100ms

// ============================================
// CLASE FILTRO KALMAN (Tu estructura original)
// ============================================
class FiltroKalman {
  private:
    float Q; // Varianza del proceso
    float R; // Varianza de la medición (ruido)
    float P; // Estimación del error de covarianza
    float K; // Ganancia de Kalman
    float X; // Valor estimado (resultado)
  
  public:
    FiltroKalman(float q = 0.05, float r = 0.4) { // Ajustados para temperatura firme
      Q = q;
      R = r;
      P = 1.0;
      K = 0.0;
      X = 0.0;
    }
    
    float actualizar(float medicion) {
      P = P + Q;
      K = P / (P + R);
      X = X + K * (medicion - X);
      P = (1.0 - K) * P;
      return X;
    }
    
    void reiniciar(float valor_inicial = 25.0) {
      X = valor_inicial;
      P = 1.0;
      K = 0.0;
    }
};

// Instanciar el filtro Kalman
FiltroKalman filtroTEMP(0.05, 0.4); 
float tempFiltrada = 25.0;

void setup() {
  Serial.begin(19200); 
  pinMode(PIN_SENSOR, INPUT);
  
  // Inicializar el filtro Kalman asumiendo temperatura ambiente inicial
  filtroTEMP.reiniciar(25.0);
}

void loop() {
  unsigned long tiempoActual = millis();

  if (tiempoActual - tiempoAnterior >= intervalo) {
    tiempoAnterior = tiempoActual;

    // 1. Muestreo rápido para ruido
    long sumaADC = 0;
    for(int i = 0; i < 5; i++) {
      sumaADC += analogRead(PIN_SENSOR);
    }
    float adcPromedio = (float)sumaADC / 5.0;
    
    // 2. Convertir a Voltaje real leído
    float voltajeLeido = adcPromedio * 5.0 / 1023.0;
    
    // 3. APLICAR CORRECCIÓN DE TU HARDWARE (Offset)
    // Le restamos los 0.144V de desfase que descubrimos en tu placa
    float voltajeCorregido = voltajeLeido - 0.144;
    
    // 4. Calcular la Temperatura usando la pendiente original de tu tabla
    // Tomando como base: 0°C = 0.54V y 100°C = 3.09V
    float tempInstantanea = 0.0;
    if (voltajeCorregido >= 0.54) {
      // Fórmula de la recta original: T = (V - 0.54) * (100.0 - 0.0) / (3.09 - 0.54)
      tempInstantanea = (voltajeCorregido - 0.54) * 100.0 / 2.55;
    } else {
      tempInstantanea = 0.0; // Evitar valores negativos si baja de 0°C
    }
    
    // 5. Filtro Kalman para clavar el decimal
    tempFiltrada = filtroTEMP.actualizar(tempInstantanea);
    
    // 6. Enviar al Maestro
    Serial.print("T:");
    Serial.println(tempFiltrada, 1); 
  }
}