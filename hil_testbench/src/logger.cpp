//=============================================================================
// logger.cpp — Implementación del Registro Duplicado HIL (Serial + SPIFFS)
//=============================================================================

#include "logger.h"

// Desdefinir la macro Serial para comunicarse con el puerto de hardware
#undef Serial

DualLoggerClass Logger;

void DualLoggerClass::begin(unsigned long baud) {
    Serial.begin(baud);
}

bool DualLoggerClass::beginSPIFFS() {
    if (!SPIFFS.begin(true)) {
        Serial.println("[-] Error al montar SPIFFS!");
        return false;
    }
    Serial.println("[+] SPIFFS montado con exito.");
    return true;
}

void DualLoggerClass::startLog(const char* path, bool append) {
    if (_file) {
        _file.close();
    }
    _file = SPIFFS.open(path, append ? FILE_APPEND : FILE_WRITE);
    if (!_file) {
        Serial.println("[-] Error al abrir el archivo log para escritura.");
    } else {
        Serial.printf("[+] Registro HIL iniciado en %s (%s)\n", 
                      path, append ? "APPEND" : "WRITE");
    }
}

void DualLoggerClass::stopLog() {
    if (_file) {
        _file.flush();
        _file.close();
        Serial.println("[+] Registro HIL finalizado.");
    }
}

void DualLoggerClass::dumpLog(const char* path) {
    File file = SPIFFS.open(path, FILE_READ);
    if (!file) {
        Serial.printf("[-] No se pudo abrir %s para lectura.\n", path);
        return;
    }
    Serial.printf("\n===== CONTENIDO DEL ARCHIVO LOG (%s) =====\n", path);
    while (file.available()) {
        Serial.write(file.read());
    }
    Serial.println("========================================================\n");
    file.close();
}

void DualLoggerClass::deleteLog(const char* path) {
    if (SPIFFS.exists(path)) {
        SPIFFS.remove(path);
        Serial.printf("[+] Archivo %s eliminado de SPIFFS.\n", path);
    } else {
        Serial.printf("[-] El archivo %s no existe en SPIFFS.\n", path);
    }
}

size_t DualLoggerClass::write(uint8_t c) {
    Serial.write(c);
    if (_file) {
        _file.write(c);
    }
    return 1;
}

size_t DualLoggerClass::write(const uint8_t *buffer, size_t size) {
    Serial.write(buffer, size);
    if (_file) {
        _file.write(buffer, size);
        _file.flush();
    }
    return size;
}

int DualLoggerClass::available() {
    return Serial.available();
}

int DualLoggerClass::read() {
    return Serial.read();
}

int DualLoggerClass::peek() {
    return Serial.peek();
}

void DualLoggerClass::flush() {
    Serial.flush();
    if (_file) {
        _file.flush();
    }
}
