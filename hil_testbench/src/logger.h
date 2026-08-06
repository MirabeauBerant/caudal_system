//=============================================================================
// logger.h — Redirección e Interceptación de E/S Serial para Registro HIL
//
// Permite guardar de forma persistente y transparente todas las salidas 
// de la suite de pruebas HIL en un archivo .txt en SPIFFS.
//=============================================================================

#pragma once
#include <Arduino.h>
#include <FS.h>
#include <SPIFFS.h>

class DualLoggerClass : public Stream {
public:
    void begin(unsigned long baud);
    bool beginSPIFFS();
    void startLog(const char* path, bool append = false);
    void stopLog();
    void dumpLog(const char* path);
    void deleteLog(const char* path);

    // Print implementation
    virtual size_t write(uint8_t c) override;
    virtual size_t write(const uint8_t *buffer, size_t size) override;

    // Stream implementation
    virtual int available() override;
    virtual int read() override;
    virtual int peek() override;
    virtual void flush() override;

private:
    File _file;
};

extern DualLoggerClass Logger;

// Redirección transparente de Serial a Logger
#define Serial Logger
