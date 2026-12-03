import '../../models/api/api_models.dart';
import 'api_client.dart';
import 'api_exception.dart';

/// Paginated list result for `GET /api/patients`.
class PatientsPage {
  const PatientsPage({
    required this.patients,
    required this.pagination,
  });

  final List<ApiPatient> patients;
  final ApiPagination pagination;
}

/// REST service matching `/api/patients/*` endpoints.
class PatientsApiService {
  const PatientsApiService(this._client);

  final ApiClient _client;

  Future<PatientsPage> listPatients({
    String? status,
    String? ward,
    String? search,
    int? limit,
    int? offset,
  }) async {
    final json = await _client.get(
      '/patients',
      queryParameters: {
        'status': status,
        'ward': ward,
        'search': search,
        'limit': limit,
        'offset': offset,
      },
    );

    final rawList = json['patients'];
    if (rawList is! List) {
      throw const ApiException(
        kind: ApiErrorKind.malformedResponse,
        message: 'Patients response is missing "patients" array.',
      );
    }

    final patients = rawList
        .whereType<Map<String, dynamic>>()
        .map(ApiPatient.fromJson)
        .toList();

    final rawPagination = json['pagination'];
    final pagination = rawPagination is Map<String, dynamic>
        ? ApiPagination.fromJson(rawPagination)
        : ApiPagination(limit: limit ?? 50, offset: offset ?? 0, count: patients.length);

    return PatientsPage(patients: patients, pagination: pagination);
  }

  Future<ApiPatient> getPatientById(int id) async {
    final json = await _client.get('/patients/$id');
    final rawPatient = json['patient'];
    if (rawPatient is! Map<String, dynamic>) {
      throw const ApiException(
        kind: ApiErrorKind.malformedResponse,
        message: 'Patient response is missing "patient" object.',
      );
    }
    return ApiPatient.fromJson(rawPatient);
  }

  Future<ApiPatient> createPatient({
    required String patientCode,
    required String fullName,
    String? ward,
    String? bedNumber,
    int? assignedDeviceId,
    String? notes,
  }) async {
    final body = <String, dynamic>{
      'patientCode': patientCode,
      'fullName': fullName,
      'ward': ?ward,
      'bedNumber': ?bedNumber,
      'assignedDeviceId': ?assignedDeviceId,
      'notes': ?notes,
    };

    final json = await _client.post('/patients', body: body);
    final rawPatient = json['patient'];
    if (rawPatient is! Map<String, dynamic>) {
      throw const ApiException(
        kind: ApiErrorKind.malformedResponse,
        message: 'Create patient response is missing "patient" object.',
      );
    }
    return ApiPatient.fromJson(rawPatient);
  }

  Future<ApiPatient> updatePatient(
    int id, {
    String? fullName,
    String? ward,
    String? bedNumber,
    int? assignedDeviceId,
    String? notes,
  }) async {
    final body = <String, dynamic>{
      'fullName': ?fullName,
      'ward': ?ward,
      'bedNumber': ?bedNumber,
      'assignedDeviceId': ?assignedDeviceId,
      'notes': ?notes,
    };

    final json = await _client.patch('/patients/$id', body: body);
    final rawPatient = json['patient'];
    if (rawPatient is! Map<String, dynamic>) {
      throw const ApiException(
        kind: ApiErrorKind.malformedResponse,
        message: 'Update patient response is missing "patient" object.',
      );
    }
    return ApiPatient.fromJson(rawPatient);
  }

  Future<ApiPatient> updatePatientStatus(int id, String status) async {
    final json = await _client.patch(
      '/patients/$id/status',
      body: {'status': status},
    );
    final rawPatient = json['patient'];
    if (rawPatient is! Map<String, dynamic>) {
      throw const ApiException(
        kind: ApiErrorKind.malformedResponse,
        message: 'Status update response is missing "patient" object.',
      );
    }
    return ApiPatient.fromJson(rawPatient);
  }

  Future<List<ApiVitalReading>> getPatientVitals(
    int patientId, {
    String? clinicalStatus,
    DateTime? from,
    DateTime? to,
    int? limit,
    int? offset,
  }) async {
    final json = await _client.get(
      '/patients/$patientId/vitals',
      queryParameters: {
        'clinicalStatus': clinicalStatus,
        'from': from?.toUtc().toIso8601String(),
        'to': to?.toUtc().toIso8601String(),
        'limit': limit,
        'offset': offset,
      },
    );

    final rawList = json['vitals'];
    if (rawList is! List) {
      throw const ApiException(
        kind: ApiErrorKind.malformedResponse,
        message: 'Patient vitals response is missing "vitals" array.',
      );
    }

    return rawList
        .whereType<Map<String, dynamic>>()
        .map(ApiVitalReading.fromJson)
        .toList();
  }
}
