# Two-bed ESP32 firmware

This sketch reads two MAX30102 sensors using separate I²C buses on one ESP32. The ESP32 sends one HTTPS packet per sensor. The backend looks up the active patient assigned to that sensor node and publishes that patient's reading to the website and app.

| Backend bed | Firmware node UID | ESP32 wiring |
| --- | --- | --- |
| B-08 | `NODE-PM-01` | SDA GPIO 21, SCL GPIO 22 |
| B-09 | `NODE-PM-02` | SDA GPIO 25, SCL GPIO 26 |

Both backend nodes are linked to gateway `ESP32-GW-01`. The backend uses the `pro_mini_node` device type for these sensor records. In this circuit, the ESP32 reads both sensors directly.

## Set up the two beds

Use administrator access with the [deployment guide](../../../docs/DEPLOYMENT_HARDWARE_TEST.md). Reuse matching records so the existing test bed and its history stay together.

1. Find or register `ESP32-GW-01` in `/api/devices` as an `esp32_gateway`. Set its per-gateway `ingestKey` and put the same value in the sketch's local `secrets.h` as `GATEWAY_INGEST_KEY`.
2. Register or verify `NODE-PM-01` and `NODE-PM-02` in `/api/devices` with `deviceType: "pro_mini_node"` and `parentGatewayId` set to the gateway's numeric ID. Use the numeric ID returned for each node in the next step.
3. Verify the existing B-08 and B-09 records have the sensor assignments above. If an assignment needs changing, update only the existing test record via `PATCH /api/patients/<patient-id>`, using the numeric sensor ID for `assignedDeviceId`.
4. Open **Patients & Beds** in the website or app. The patient assignments create the bed entries. Sensor packets update their vitals, and a valid packet returns HTTP `201` in the Arduino Serial Monitor.

## Build and validate

- Select **ESP32 Dev Module**. This sketch was built with Arduino ESP32 core 3.3.12 and the SparkFun MAX3010x Pulse and Proximity Sensor Library 1.1.2.
- Copy `secrets.example.h` to `secrets.h` beside the sketch if needed. Set the Wi-Fi credentials and registered gateway key there. Arduino syncs network time before using the ESP32 CA bundle to verify Railway's HTTPS certificate.
- Flash the board, open Serial Monitor at `115200` baud, and test one sensor at a time. The serial output identifies the node that sent a reading. Test both together and confirm each updates its own bed.
- `valid accepted (201)` confirms real values reached the backend. `missing accepted (201)` means the sensor did not get a stable reading. `sensor_error accepted (201)` means the sensor was undetected or stopped returning samples. Missing readings and sensor errors are sent without numeric vitals, and unavailable sensors are retried automatically.
- HTTP `401` indicates an unknown gateway or an invalid gateway key. HTTP `404` can indicate a missing sensor or patient record. HTTP `403` or `409` can indicate disabled hardware or a gateway, sensor, or patient assignment mismatch.
