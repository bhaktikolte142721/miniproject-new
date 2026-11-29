# SENTINEL-Ward Wireless Patient Vitals Monitoring System

Fresh implementation of the SENTINEL-Ward Wireless Patient Vitals Monitoring System with a single shared backend and SQLite database serving both the desktop nurse web application and the Flutter mobile application, fed by ESP32 + Arduino Pro Mini + nRF24L01 telemetry hardware.

## Project Structure

- `backend/` — Shared Node.js + Express backend (REST API + real-time updates)
- `database/` — Single shared SQLite database directory and schema migrations
- `web/` — Desktop nurse-facing web application
- `mobile/` — Flutter mobile application
- `firmware/` — ESP32 gateway and Arduino Pro Mini + nRF24L01 sensor node firmware
- `docs/` — Architecture, API contracts, and system documentation

## Development Roadmap

1. Backend + Database
2. Desktop Web App
3. Hardware Integration
4. Full Desktop Testing
5. Flutter Mobile App
6. Cross-platform Testing
7. Deployment

See [docs/README.md](docs/README.md) for architecture boundaries and planned module responsibilities.
