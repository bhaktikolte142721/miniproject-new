#include <Wire.h>
#include <WiFi.h>
#include <WiFiClientSecure.h>
#include <HTTPClient.h>
#include <time.h>
#include "MAX30105.h"
#include "spo2_algorithm.h"
#include "secrets.h"

// ===================== 1. WI-FI & BACKEND CONFIG =====================
const char* GATEWAY_UID   = "ESP32-GW-01";
const char* SERVER_URL    = "https://miniproject-new-production.up.railway.app/api/telemetry/ingest";

// Keep these UIDs in sync with the sensor assignments in Railway Patients & Beds.
const char* NODE_UID_1    = "NODE-PM-01";
const char* NODE_UID_2    = "NODE-PM-02";

// ===================== 2. I2C & SENSOR CONFIG ========================
#define SDA_1 21
#define SCL_1 22
#define SDA_2 25
#define SCL_2 26

const uint32_t FINGER_THRESHOLD = 50000; // IR value below this = no finger placed
const int32_t  BUFFER_LENGTH    = 100;   // 100 samples @ 25 Hz = 4 seconds per reading

MAX30105 sensor1;
MAX30105 sensor2;
bool sensor1Ready = false;
bool sensor2Ready = false;

enum class ReadingStatus { valid, missing, sensorError };

struct TelemetryState {
  ReadingStatus lastAccepted = ReadingStatus::valid;
  unsigned long lastAcceptedAt = 0;
};

TelemetryState telemetry1;
TelemetryState telemetry2;
uint32_t irBuffer1[BUFFER_LENGTH], redBuffer1[BUFFER_LENGTH];
uint32_t irBuffer2[BUFFER_LENGTH], redBuffer2[BUFFER_LENGTH];

unsigned long lastWifiCheck = 0;
unsigned long lastSensorCheck = 0;
constexpr unsigned long SENSOR_RETRY_MS = 10000;
constexpr unsigned long UNAVAILABLE_REPORT_MS = 15000;

// ===================== 3. SENSOR SETUP HELPER ========================
void configureSensor(MAX30105 &sensor) {
  // LED brightness=60, sampleAverage=4, ledMode=2 (Red+IR), sampleRate=100 (100/4 = 25 Hz),
  // pulseWidth=411, adcRange=4096
  sensor.setup(60, 4, 2, 100, 411, 4096);
  sensor.clearFIFO();
}

bool startSensor(MAX30105 &sensor, TwoWire &wire, const char* nodeUid, int sda, int scl) {
  if (!sensor.begin(wire, I2C_SPEED_FAST)) {
    Serial.printf("[%s] Sensor not detected on SDA=%d SCL=%d. Will retry.\n", nodeUid, sda, scl);
    return false;
  }
  configureSensor(sensor);
  Serial.printf("[%s] Sensor online on SDA=%d SCL=%d.\n", nodeUid, sda, scl);
  return true;
}

// ===================== 4. WI-FI HELPER ===============================
void ensureWiFiConnected() {
  if (WiFi.status() == WL_CONNECTED) return;
  if (millis() - lastWifiCheck < 5000) return;
  lastWifiCheck = millis();

  Serial.println("[WiFi] Disconnected. Reconnecting...");
  WiFi.disconnect();
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
}

// ===================== 5. HTTPS POST HELPER ==========================
bool sendTelemetry(const char* nodeUid, ReadingStatus status, int32_t hr = 0, int32_t spo2 = 0) {
  if (WiFi.status() != WL_CONNECTED) {
    Serial.println("[HTTP] Skipped: Wi-Fi not connected");
    return false;
  }

  // Synchronize the wall clock before verifying the server certificate.
  if (time(nullptr) < 1704067200) {
    Serial.println("[HTTPS] Waiting for network time");
    return false;
  }

  WiFiClientSecure client;
  client.useBuiltinCACertBundle();
  client.setTimeout(5);
  client.setHandshakeTimeout(5);

  HTTPClient http;
  http.setConnectTimeout(5000);
  http.setTimeout(5000);
  http.setReuse(false);

  if (!http.begin(client, SERVER_URL)) {
    Serial.println("[HTTP] Failed to initialize HTTPS connection");
    client.stop();
    return false;
  }

  http.addHeader("Content-Type", "application/json");
  http.addHeader("X-Device-Token", GATEWAY_INGEST_KEY);

  char payload[256];
  const char* statusName = status == ReadingStatus::valid
    ? "valid" : status == ReadingStatus::missing ? "missing" : "sensor_error";
  const int length = status == ReadingStatus::valid
    ? snprintf(payload, sizeof(payload),
      "{\"gatewayUid\":\"%s\",\"nodeUid\":\"%s\",\"heartRate\":%ld,\"spo2\":%ld}",
      GATEWAY_UID, nodeUid, (long)hr, (long)spo2)
    : snprintf(payload, sizeof(payload),
      "{\"gatewayUid\":\"%s\",\"nodeUid\":\"%s\",\"telemetryStatus\":\"%s\"}",
      GATEWAY_UID, nodeUid, statusName);
  bool accepted = false;
  if (length < 0 || static_cast<size_t>(length) >= sizeof(payload)) {
    Serial.println("[HTTPS] Telemetry payload is too long");
  } else {
    const int httpStatus = http.POST(String(payload));
    if (httpStatus == 201) {
      accepted = true;
      Serial.printf("[HTTPS] %s %s accepted (201)\n", nodeUid, statusName);
    } else if (httpStatus > 0) {
      Serial.printf("[HTTPS] %s %s rejected (HTTP %d)\n", nodeUid, statusName, httpStatus);
    } else {
      Serial.printf("[HTTPS] %s: %s\n", nodeUid, http.errorToString(httpStatus).c_str());
    }
  }

  http.end();
  client.stop();
  return accepted;
}

// ===================== 6. PROCESS & SEND HELPER ======================
void reportUnavailable(const char* nodeUid, TelemetryState &state, ReadingStatus status) {
  if (state.lastAccepted == status && millis() - state.lastAcceptedAt < UNAVAILABLE_REPORT_MS) return;
  if (sendTelemetry(nodeUid, status)) {
    state.lastAccepted = status;
    state.lastAcceptedAt = millis();
  }
}

void processAndSend(const char* nodeUid, TelemetryState &state, uint32_t* irBuf, uint32_t* redBuf) {
  uint64_t irSum = 0;
  for (int i = 0; i < BUFFER_LENGTH; i++) irSum += irBuf[i];
  uint32_t avgIR = irSum / BUFFER_LENGTH;

  if (avgIR < FINGER_THRESHOLD) {
    Serial.printf("[%s] No finger detected (avgIR=%lu).\n", nodeUid, (unsigned long)avgIR);
    reportUnavailable(nodeUid, state, ReadingStatus::missing);
    return;
  }

  int32_t spo2 = 0, heartRate = 0;
  int8_t  validSPO2 = 0, validHeartRate = 0;

  maxim_heart_rate_and_oxygen_saturation(
    irBuf, BUFFER_LENGTH, redBuf,
    &spo2, &validSPO2, &heartRate, &validHeartRate
  );

  Serial.printf("[%s] Raw -> HR=%ld (valid=%d) | SpO2=%ld%% (valid=%d)\n",
                nodeUid, (long)heartRate, validHeartRate, (long)spo2, validSPO2);

  if (validHeartRate && validSPO2 &&
      heartRate >= 40 && heartRate <= 200 &&
      spo2 >= 70 && spo2 <= 100) {
    if (sendTelemetry(nodeUid, ReadingStatus::valid, heartRate, spo2)) {
      state.lastAccepted = ReadingStatus::valid;
      state.lastAcceptedAt = millis();
    }
  } else {
    Serial.printf("[%s] Reading unstable. Keep finger still.\n", nodeUid);
    reportUnavailable(nodeUid, state, ReadingStatus::missing);
  }
}

// ===================== 7. SETUP & LOOP ===============================
void setup() {
  Serial.begin(115200);
  delay(500);
  Serial.println("\n=== SENTINEL-Ward: ESP32 Dual-MAX30102 Direct Gateway ===");

  // Initialize I2C Bus 0 (Sensor 1)
  Wire.begin(SDA_1, SCL_1, 400000);
  Wire1.begin(SDA_2, SCL_2, 400000);
  sensor1Ready = startSensor(sensor1, Wire, NODE_UID_1, SDA_1, SCL_1);
  sensor2Ready = startSensor(sensor2, Wire1, NODE_UID_2, SDA_2, SCL_2);
  lastSensorCheck = millis();

  // Connect to Wi-Fi
  WiFi.mode(WIFI_STA);
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);
  configTime(0, 0, "pool.ntp.org", "time.google.com");
  Serial.print("[WiFi] Connecting");
  unsigned long startAttempt = millis();
  while (WiFi.status() != WL_CONNECTED && millis() - startAttempt < 15000) {
    delay(500);
    Serial.print(".");
  }

  if (WiFi.status() == WL_CONNECTED) {
    Serial.print("\n[WiFi] Connected! IP: ");
    Serial.println(WiFi.localIP());
  } else {
    Serial.println("\n[WiFi] Timed out. Will retry in loop.");
  }

  delay(2000); // Brief settle delay before first capture/POST
}

void loop() {
  ensureWiFiConnected();
  if (millis() - lastSensorCheck >= SENSOR_RETRY_MS) {
    lastSensorCheck = millis();
    if (!sensor1Ready) sensor1Ready = startSensor(sensor1, Wire, NODE_UID_1, SDA_1, SCL_1);
    if (!sensor2Ready) sensor2Ready = startSensor(sensor2, Wire1, NODE_UID_2, SDA_2, SCL_2);
  }

  // Clear FIFOs so samples accumulated during the previous HTTPS POST are discarded
  if (sensor1Ready) sensor1.clearFIFO();
  if (sensor2Ready) sensor2.clearFIFO();

  int idx1 = sensor1Ready ? 0 : BUFFER_LENGTH;
  int idx2 = sensor2Ready ? 0 : BUFFER_LENGTH;

  // Capture 100 synchronized samples (~4 seconds) from all connected sensors
  unsigned long captureStart = millis();
  while ((idx1 < BUFFER_LENGTH || idx2 < BUFFER_LENGTH) && (millis() - captureStart < 7000)) {
    if (sensor1Ready && idx1 < BUFFER_LENGTH) {
      sensor1.check();
      while (sensor1.available() && idx1 < BUFFER_LENGTH) {
        redBuffer1[idx1] = sensor1.getFIFORed();
        irBuffer1[idx1]  = sensor1.getFIFOIR();
        sensor1.nextSample();
        idx1++;
      }
    }

    if (sensor2Ready && idx2 < BUFFER_LENGTH) {
      sensor2.check();
      while (sensor2.available() && idx2 < BUFFER_LENGTH) {
        redBuffer2[idx2] = sensor2.getFIFORed();
        irBuffer2[idx2]  = sensor2.getFIFOIR();
        sensor2.nextSample();
        idx2++;
      }
    }
    delay(2);
  }

  // Compute HR/SpO2 and POST to Railway
  if (sensor1Ready && idx1 == BUFFER_LENGTH) {
    processAndSend(NODE_UID_1, telemetry1, irBuffer1, redBuffer1);
  } else {
    if (sensor1Ready) Serial.printf("[%s] Sample timeout (%d/%ld).\n", NODE_UID_1, idx1, (long)BUFFER_LENGTH);
    sensor1Ready = false;
    reportUnavailable(NODE_UID_1, telemetry1, ReadingStatus::sensorError);
  }
  if (sensor2Ready && idx2 == BUFFER_LENGTH) {
    processAndSend(NODE_UID_2, telemetry2, irBuffer2, redBuffer2);
  } else {
    if (sensor2Ready) Serial.printf("[%s] Sample timeout (%d/%ld).\n", NODE_UID_2, idx2, (long)BUFFER_LENGTH);
    sensor2Ready = false;
    reportUnavailable(NODE_UID_2, telemetry2, ReadingStatus::sensorError);
  }
  delay(200);
}
