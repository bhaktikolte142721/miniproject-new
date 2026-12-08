import { getDatabase } from '../db/connection.js';
import { AppError } from '../middleware/errorHandler.js';
import { getDeviceById, registerDevice } from './deviceService.js';
import { createPatient, getPatientById } from './patientService.js';

export function provisionHardwareBed({ gatewayId, nodeUid, patientCode, fullName, ward, bedNumber }, actor) {
  const db = getDatabase();
  const sensorUid = nodeUid.trim();
  const patientDetails = {
    patientCode: patientCode.trim(),
    fullName: fullName.trim(),
    ward: ward.trim(),
    bedNumber: bedNumber.trim(),
  };

  return db.transaction(() => {
    const gateway = getDeviceById(gatewayId);
    if (gateway.deviceType !== 'esp32_gateway' ||
        ['maintenance', 'decommissioned'].includes(gateway.status)) {
      throw new AppError('Select an available ESP32 gateway', {
        statusCode: 400,
        code: 'INVALID_PARENT_GATEWAY',
      });
    }

    const existingSensor = db.prepare('SELECT id FROM devices WHERE device_uid = ?').get(sensorUid);
    const sensor = existingSensor
      ? getDeviceById(existingSensor.id)
      : registerDevice({
        deviceUid: sensorUid,
        deviceName: sensorUid,
        deviceType: 'pro_mini_node',
        parentGatewayId: gateway.id,
      }, actor);

    if (sensor.deviceType !== 'pro_mini_node' ||
        sensor.parentGatewayId !== gateway.id ||
        ['maintenance', 'decommissioned'].includes(sensor.status)) {
      throw new AppError('The sensor UID already belongs to an unavailable device or a different gateway', {
        statusCode: 409,
        code: 'SENSOR_ASSIGNMENT_CONFLICT',
      });
    }

    const assignedPatient = sensor.assignedPatient && getPatientById(sensor.assignedPatient.id);
    if (assignedPatient &&
        assignedPatient.patientCode === patientDetails.patientCode &&
        assignedPatient.fullName === patientDetails.fullName &&
        assignedPatient.ward === patientDetails.ward &&
        assignedPatient.bedNumber === patientDetails.bedNumber) {
      return { patient: assignedPatient, device: sensor, created: false };
    }

    const patient = createPatient({ ...patientDetails, assignedDeviceId: sensor.id }, actor);
    return { patient, device: getDeviceById(sensor.id), created: true };
  }).immediate();
}
