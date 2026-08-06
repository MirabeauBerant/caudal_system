// ============================================
// MAESTRO - RECEPTOR DE TEMP CON LCD 16x2
// REFRESH EN TIEMPO REAL
// ============================================

#include <Wire.h>
#include <LiquidCrystal_I2C.h>

// Configuración de la pantalla LCD I2C (Dirección estándar 0x27)
LiquidCrystal_I2C lcd(0x27, 16, 2);
String cadenaRX = "";

void setup() {
  Serial.begin(19200); // Misma velocidad de baudios que el esclavo
  
  lcd.init();
  lcd.backlight();
  lcd.clear();
  
  // Imprimir el encabezado fijo
  lcd.setCursor(0, 0);
  lcd.print("TEMPERATURA:");
}

void loop() {
  // Procesar datos mientras ingresen por el bus RS485
  while (Serial.available() > 0) {
    char c = Serial.read();
    
    // Si detectamos un fin de línea, procesamos la cadena armada
    if (c == '\n') {
      cadenaRX.trim(); // Elimina espacios o retornos de carro residuales (\r)
      
      // Comprobar que la trama empiece con el prefijo "T:"
      if (cadenaRX.startsWith("T:")) {
        // Extraer el valor numérico saltando los dos primeros caracteres ("T:")
        String valorStr = cadenaRX.substring(2);
        float temperatura = valorStr.toFloat();
        
        // Escribir la temperatura de inmediato en la segunda fila del LCD
        lcd.setCursor(0, 1);
        lcd.print(temperatura, 1); // 1 decimal para estabilidad en pantalla
        lcd.print(" C      ");     // Espacios para borrar caracteres viejos
      }
      
      cadenaRX = ""; // Vaciar el buffer para la siguiente trama
    } 
    else if (c != '\r') {
      // Almacenar el carácter recibido si no es un retorno de carro
      cadenaRX += c;
    }
    
    // Resguardo por si ingresa ruido al cable y la cadena crece sin control
    if (cadenaRX.length() > 15) {
      cadenaRX = "";
    }
  }
}