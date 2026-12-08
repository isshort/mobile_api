import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_api/mobile_api.dart';

import 'model/auth_response.dart';
import 'model/general_error.dart';
import 'model/shipper_register.dart';

ApiConfig _config({
  String path = '',
  ICacheRepo? appCache,
  Map<String, String> headers = const {},
  PageFieldKeys pageFieldKeys = const PageFieldKeys(),
}) {
  return ApiConfig(
    apiUrl: Uri(scheme: 'https', host: 'api.example.test', path: path),
    refreshTokenPath: '/api/accounts/refresh',
    appCache: appCache,
    pageFieldKeys: pageFieldKeys,
    headers: {
      HttpHeadersConst.marketplace: 'ml',
      HttpHeadersConst.userAgent: 'mlApp',
      HttpHeadersConst.acceptLanguage: 'en',
      ...headers,
    },
  );
}

InMemoryCacheRepo _tokenCache(String token) =>
    InMemoryCacheRepo({CoreCacheKey.accessToken: token});

const _hibetaHeaders = {
  'referer': 'https://teststore.hibeta.kz/',
  'x-hibeta-country-locked': 'true',
  'x-hibeta-language': 'tr',
  'x-hibeta-storefront-host': 'teststore.hibeta.kz',
  'x-hibeta-tenant-country': 'KZ',
  'x-hibeta-tenant-mode': 'single-country',
};

class ProjectToken extends IBOAuth2Token {
  ProjectToken({
    required super.accessToken,
    required super.refreshToken,
    required this.tenantId,
  });

  factory ProjectToken.fromJson(Map<String, dynamic> json) => ProjectToken(
    accessToken: json['accessToken'] as String,
    refreshToken: json['refreshToken'] as String,
    tenantId: json['tenantId'] as String? ?? '',
  );

  final String tenantId;
}

void main() {
  group('IHttpImpl', () {
    test('decodes successful JSON responses', () async {
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/shipper/login');
        expect(request.headers[HttpHeadersConst.authorization], isNull);
        expect(request.headers[HttpHeadersConst.marketplace], 'ml');

        return http.Response(
          jsonEncode({
            'accessToken': 'access-token',
            'userId': 'user-id',
            'email': 'shipper@example.test',
            'roles': ['Shipper'],
          }),
          200,
        );
      });
      final api = IHttpImpl(apiConfig: _config(), httpClient: client);

      final response = await api.baseMethod<AuthResponse, GeneralError>(
        '/api/shipper/login',
        dataFromJson: AuthResponse.fromJson,
        errorFromJson: GeneralError.fromJson,
        requestType: RequestType.post,
        body: {'email': 'shipper@example.test', 'password': 'secret'},
      );

      expect(response, isA<Success<AuthResponse, GeneralError>>());
      final success = response as Success<AuthResponse, GeneralError>;
      expect(success.statusCode, 200);
      expect(success.value.accessToken, 'access-token');
    });

    test('treats 202 JSON responses as success', () async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'accessToken': 'accepted-token',
            'userId': 'user-id',
            'email': 'shipper@example.test',
            'roles': ['Shipper'],
          }),
          202,
        );
      });
      final api = IHttpImpl(apiConfig: _config(), httpClient: client);

      final response = await api.baseMethod<AuthResponse, GeneralError>(
        '/api/jobs',
        dataFromJson: AuthResponse.fromJson,
        errorFromJson: GeneralError.fromJson,
        requestType: RequestType.post,
      );

      expect(response, isA<Success<AuthResponse, GeneralError>>());
      final success = response as Success<AuthResponse, GeneralError>;
      expect(success.statusCode, 202);
      expect(success.value.accessToken, 'accepted-token');
    });

    test('maps 204 empty responses with emptySuccessBuilder', () async {
      final client = MockClient((request) async {
        expect(request.method, 'DELETE');
        return http.Response('', 204);
      });
      final api = IHttpImpl(apiConfig: _config(), httpClient: client);

      final response = await api.baseMethod<AuthResponse, GeneralError>(
        '/api/session',
        dataFromJson: AuthResponse.fromJson,
        errorFromJson: GeneralError.fromJson,
        requestType: RequestType.delete,
        emptySuccessBuilder: (statusCode) =>
            const AuthResponse(accessToken: 'deleted'),
      );

      expect(response, isA<Success<AuthResponse, GeneralError>>());
      final success = response as Success<AuthResponse, GeneralError>;
      expect(success.statusCode, 204);
      expect(success.value.accessToken, 'deleted');
    });

    test('returns clear failure for 204 without emptySuccessBuilder', () async {
      final client = MockClient((request) async {
        return http.Response('', 204);
      });
      final api = IHttpImpl(apiConfig: _config(), httpClient: client);

      final response = await api.baseMethod<AuthResponse, GeneralError>(
        '/api/session',
        dataFromJson: AuthResponse.fromJson,
        errorFromJson: GeneralError.fromJson,
        requestType: RequestType.delete,
      );

      expect(response, isA<Failure<AuthResponse, GeneralError>>());
      final failure = response as Failure<AuthResponse, GeneralError>;
      expect(failure.exception.status, 204);
      expect(failure.exception.reasonPhrase, contains('emptySuccessBuilder'));
    });

    test('preserves status for empty non-2xx failures', () async {
      final client = MockClient((request) async {
        return http.Response('', 404, reasonPhrase: 'Not Found');
      });
      final api = IHttpImpl(apiConfig: _config(), httpClient: client);

      final response = await api.baseMethod<AuthResponse, GeneralError>(
        '/api/missing',
        dataFromJson: AuthResponse.fromJson,
        errorFromJson: GeneralError.fromJson,
        requestType: RequestType.get,
      );

      expect(response, isA<Failure<AuthResponse, GeneralError>>());
      final failure = response as Failure<AuthResponse, GeneralError>;
      expect(failure.exception.status, 404);
      expect(failure.exception.reasonPhrase, 'Not Found');
    });

    test('decodes error JSON responses', () async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'code': 'Invalid Credentials',
            'description': 'Credentials are incorrect',
          }),
          400,
          reasonPhrase: 'Bad Request',
        );
      });
      final api = IHttpImpl(apiConfig: _config(), httpClient: client);

      final response = await api.baseMethod<AuthResponse, GeneralError>(
        '/api/shipper/login',
        dataFromJson: AuthResponse.fromJson,
        errorFromJson: GeneralError.fromJson,
        requestType: RequestType.post,
        body: {'email': 'shipper@example.test', 'password': 'wrong'},
      );

      expect(response, isA<Failure<AuthResponse, GeneralError>>());
      final failure = response as Failure<AuthResponse, GeneralError>;
      expect(failure.exception.reasonPhrase, 'Invalid Credentials');
      expect(failure.exception.detail, 'Credentials are incorrect');
    });

    test('builds GET requests from the configured base URL', () async {
      final client = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.toString(), 'https://api.example.test/users?page=1');
        return http.Response('ok', 200);
      });
      final api = IHttpImpl(apiConfig: _config(), httpClient: client);

      final response = await api.get('/users', params: {'page': '1'});

      expect(response.statusCode, 200);
      expect(response.body, 'ok');
    });

    test('raw GET treats 204 as a successful empty response', () async {
      final client = MockClient((request) async {
        return http.Response('', 204);
      });
      final api = IHttpImpl(apiConfig: _config(), httpClient: client);

      final response = await api.get('/api/session');

      expect(response.statusCode, 204);
      expect(response.body, isEmpty);
    });

    test(
      'sends Authorization header when token is supplied via InMemoryCacheRepo',
      () async {
        final client = MockClient((request) async {
          expect(
            request.headers[HttpHeadersConst.authorization],
            '${HttpHeadersConst.bearer} test-token',
          );
          return http.Response(
            jsonEncode({
              'accessToken': 'new-token',
              'userId': 'u1',
              'email': 'a@b.com',
              'roles': [],
            }),
            200,
          );
        });
        final api = IHttpImpl(
          apiConfig: _config(appCache: _tokenCache('test-token')),
          httpClient: client,
        );

        final response = await api.baseMethod<AuthResponse, GeneralError>(
          '/api/me',
          dataFromJson: AuthResponse.fromJson,
          errorFromJson: GeneralError.fromJson,
          requestType: RequestType.get,
        );

        expect(response, isA<Success<AuthResponse, GeneralError>>());
      },
    );

    test('sends configured custom headers', () async {
      final client = MockClient((request) async {
        for (final entry in _hibetaHeaders.entries) {
          expect(request.headers[entry.key], entry.value);
        }
        return http.Response(
          jsonEncode({
            'accessToken': 'access-token',
            'userId': 'user-id',
            'email': 'shipper@example.test',
            'roles': ['Shipper'],
          }),
          200,
        );
      });
      final api = IHttpImpl(
        apiConfig: _config(headers: _hibetaHeaders),
        httpClient: client,
      );

      final response = await api.baseMethod<AuthResponse, GeneralError>(
        '/api/me',
        dataFromJson: AuthResponse.fromJson,
        errorFromJson: GeneralError.fromJson,
        requestType: RequestType.get,
      );

      expect(response, isA<Success<AuthResponse, GeneralError>>());
    });

    test('sends configured standard headers', () async {
      final client = MockClient((request) async {
        expect(request.headers[HttpHeadersConst.marketplace], 'ml');
        expect(request.headers[HttpHeadersConst.userAgent], 'mlApp');
        expect(request.headers[HttpHeadersConst.acceptLanguage], 'en');
        return http.Response(
          jsonEncode({
            'accessToken': 'access-token',
            'userId': 'user-id',
            'email': 'shipper@example.test',
            'roles': ['Shipper'],
          }),
          200,
        );
      });
      final api = IHttpImpl(apiConfig: _config(), httpClient: client);

      final response = await api.baseMethod<AuthResponse, GeneralError>(
        '/api/me',
        dataFromJson: AuthResponse.fromJson,
        errorFromJson: GeneralError.fromJson,
        requestType: RequestType.get,
      );

      expect(response, isA<Success<AuthResponse, GeneralError>>());
    });

    test('merges per-request headers over defaults without mutation', () async {
      final config = _config(
        headers: const {'X-Default': 'configured', 'X-Override': 'configured'},
      );
      final configuredHeaders = Map<String, String>.of(config.headers);
      final client = MockClient((request) async {
        expect(request.headers['X-Default'], 'configured');
        expect(request.headers['X-Override'], 'request');
        expect(request.headers['X-Request'], 'request-only');
        expect(request.headers[HttpHeadersConst.marketplace], 'ml');
        return http.Response(jsonEncode({'value': true}), 200);
      });
      final api = IHttpImpl(apiConfig: config, httpClient: client);

      final response = await api.baseMethod<Map<String, dynamic>, GeneralError>(
        '/api/headers',
        dataFromJson: (json) => json,
        errorFromJson: GeneralError.fromJson,
        requestType: RequestType.get,
        headers: const {'X-Override': 'request', 'X-Request': 'request-only'},
      );

      expect(response, isA<Success<Map<String, dynamic>, GeneralError>>());
      expect(config.headers, configuredHeaders);
      expect(config.headers, isNot(contains('X-Request')));
    });

    test('sends Idempotency-Key with POST, PATCH, and DELETE', () async {
      for (final requestType in [
        RequestType.post,
        RequestType.patch,
        RequestType.delete,
      ]) {
        final client = MockClient((request) async {
          expect(request.method, requestType.value);
          expect(request.headers['Idempotency-Key'], 'operation-123');
          return http.Response(jsonEncode({'value': true}), 200);
        });
        final api = IHttpImpl(apiConfig: _config(), httpClient: client);

        final response = await api
            .baseMethod<Map<String, dynamic>, GeneralError>(
              '/api/operations',
              dataFromJson: (json) => json,
              errorFromJson: GeneralError.fromJson,
              requestType: requestType,
              body: const {'amount': 10},
              headers: const {'Idempotency-Key': 'operation-123'},
            );

        expect(response, isA<Success<Map<String, dynamic>, GeneralError>>());
      }
    });

    test('preserves per-request headers after a 401 refresh retry', () async {
      var protectedCalls = 0;
      final cache = InMemoryCacheRepo(
        CacheKeyBundle.tokenPair(
          access: 'expired-token',
          refresh: 'refresh-token',
        ),
      );
      final client = MockClient((request) async {
        if (request.url.path == '/api/operations') {
          protectedCalls++;
          expect(request.headers['Idempotency-Key'], 'operation-401');
          expect(request.headers['X-Override'], 'request');
          if (protectedCalls == 1) return http.Response('', 401);
          expect(
            request.headers[HttpHeadersConst.authorization],
            '${HttpHeadersConst.bearer} renewed-token',
          );
          return http.Response(jsonEncode({'value': true}), 200);
        }

        expect(request.url.path, '/api/accounts/refresh');
        return http.Response(
          jsonEncode({
            'data': {
              'accessToken': 'renewed-token',
              'refreshToken': 'renewed-refresh-token',
            },
          }),
          200,
        );
      });
      final api = IHttpImpl(
        apiConfig: _config(
          appCache: cache,
          headers: const {'X-Override': 'configured'},
        ),
        httpClient: client,
      );

      final response = await api.baseMethod<Map<String, dynamic>, GeneralError>(
        '/api/operations',
        dataFromJson: (json) => json,
        errorFromJson: GeneralError.fromJson,
        requestType: RequestType.post,
        body: const {'amount': 10},
        headers: const {
          'Idempotency-Key': 'operation-401',
          'X-Override': 'request',
        },
      );

      expect(response, isA<Success<Map<String, dynamic>, GeneralError>>());
      expect(protectedCalls, 2);
    });

    test('DELETE sends a JSON body', () async {
      final client = MockClient((request) async {
        expect(request.method, 'DELETE');
        expect(jsonDecode(request.body), {'reason': 'duplicate'});
        expect(request.headers['Idempotency-Key'], 'delete-123');
        return http.Response(jsonEncode({'deleted': true}), 200);
      });
      final api = IHttpImpl(apiConfig: _config(), httpClient: client);

      final response = await api.baseMethod<Map<String, dynamic>, GeneralError>(
        '/api/orders/1',
        dataFromJson: (json) => json,
        errorFromJson: GeneralError.fromJson,
        requestType: RequestType.delete,
        body: const {'reason': 'duplicate'},
        headers: const {'Idempotency-Key': 'delete-123'},
      );

      expect(response, isA<Success<Map<String, dynamic>, GeneralError>>());
    });

    test('DELETE without a body remains supported', () async {
      final client = MockClient((request) async {
        expect(request.method, 'DELETE');
        expect(request.body, isEmpty);
        return http.Response('', 204);
      });
      final api = IHttpImpl(apiConfig: _config(), httpClient: client);

      final response = await api.baseMethod<bool, GeneralError>(
        '/api/orders/1',
        dataFromJson: (json) => json['deleted'] as bool,
        errorFromJson: GeneralError.fromJson,
        requestType: RequestType.delete,
        emptySuccessBuilder: (_) => true,
      );

      expect((response as Success<bool, GeneralError>).value, isTrue);
    });

    test('baseMethodType supports per-request headers', () async {
      final client = MockClient((request) async {
        expect(request.headers['X-Request'], 'typed');
        return http.Response(
          jsonEncode({
            'data': {'value': true},
          }),
          200,
        );
      });
      final api = IHttpImpl(apiConfig: _config(), httpClient: client);

      final response = await api
          .baseMethodType<Map<String, dynamic>, GeneralError>(
            '/api/typed',
            dataFromJson: (json) => json,
            errorFromJson: GeneralError.fromJson,
            requestType: RequestType.get,
            headers: const {'X-Request': 'typed'},
          );

      expect(response, isA<Success<Map<String, dynamic>, GeneralError>>());
    });

    test('multipart preserves headers, fields, and file attachments', () async {
      final tempDirectory = await Directory.systemTemp.createTemp(
        'mobile_api_multipart_',
      );
      final file = File('${tempDirectory.path}/proof.jpg');
      await file.writeAsString('image-content');
      addTearDown(() => tempDirectory.delete(recursive: true));

      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.headers['X-Request'], 'multipart');
        expect(request.headers[HttpHeadersConst.marketplace], 'ml');
        expect(
          request.headers['content-type'],
          startsWith('multipart/form-data'),
        );
        expect(request.body, contains('name="description"'));
        expect(request.body, contains('delivery proof'));
        expect(request.body, contains('filename="proof.jpg"'));
        expect(request.body, contains('image-content'));
        return http.Response(jsonEncode({'uploaded': true}), 201);
      });
      final api = IHttpImpl(apiConfig: _config(), httpClient: client);

      final response = await api.multipart<Map<String, dynamic>, GeneralError>(
        '/api/uploads',
        successFromJson: (json) => json,
        errorFromJson: GeneralError.fromJson,
        body: const {'description': 'delivery proof'},
        files: {'proof': file.path},
        headers: const {'X-Request': 'multipart'},
      );

      expect(response, isA<Success<Map<String, dynamic>, GeneralError>>());
      expect(
        (response as Success<Map<String, dynamic>, GeneralError>).statusCode,
        201,
      );
    });

    test('baseMethodJson decodes a top-level object', () async {
      final client = MockClient(
        (_) async => http.Response(jsonEncode({'name': 'object'}), 200),
      );
      final api = IHttpImpl(apiConfig: _config(), httpClient: client);

      final response = await api
          .baseMethodJson<Map<String, dynamic>, GeneralError>(
            '/api/object',
            dataFromJson: (json) => json as Map<String, dynamic>,
            errorFromJson: GeneralError.fromJson,
            requestType: RequestType.get,
          );

      expect((response as Success<Map<String, dynamic>, GeneralError>).value, {
        'name': 'object',
      });
    });

    test('baseMethodJson decodes a top-level array', () async {
      final client = MockClient(
        (_) async => http.Response(jsonEncode(['one', 'two']), 200),
      );
      final api = IHttpImpl(apiConfig: _config(), httpClient: client);

      final response = await api.baseMethodJson<List<String>, GeneralError>(
        '/api/array',
        dataFromJson: (json) => List<String>.from(json! as List<Object?>),
        errorFromJson: GeneralError.fromJson,
        requestType: RequestType.get,
      );

      expect((response as Success<List<String>, GeneralError>).value, [
        'one',
        'two',
      ]);
    });

    test('baseMethodJson decodes a top-level scalar', () async {
      final client = MockClient((_) async => http.Response('42', 200));
      final api = IHttpImpl(apiConfig: _config(), httpClient: client);

      final response = await api.baseMethodJson<int, GeneralError>(
        '/api/scalar',
        dataFromJson: (json) => (json! as num).toInt(),
        errorFromJson: GeneralError.fromJson,
        requestType: RequestType.get,
      );

      expect((response as Success<int, GeneralError>).value, 42);
    });

    test('empty 200, 201, and 204 use emptySuccessBuilder', () async {
      for (final statusCode in [200, 201, 204]) {
        final client = MockClient((_) async => http.Response('', statusCode));
        final api = IHttpImpl(apiConfig: _config(), httpClient: client);

        final response = await api.baseMethodJson<int, GeneralError>(
          '/api/empty/$statusCode',
          dataFromJson: (_) => fail('decoder must not run for an empty body'),
          errorFromJson: GeneralError.fromJson,
          requestType: RequestType.post,
          emptySuccessBuilder: (receivedStatus) => receivedStatus,
        );

        expect((response as Success<int, GeneralError>).value, statusCode);
        expect(response.statusCode, statusCode);
      }
    });

    test('refresh supports custom token subclasses and payloads', () async {
      var protectedCalls = 0;
      final cache = InMemoryCacheRepo(
        CacheKeyBundle.tokenPair(
          access: 'expired-token',
          refresh: 'refresh-token',
        ),
      );
      final client = MockClient((request) async {
        if (request.url.path == '/api/me') {
          protectedCalls++;
          if (protectedCalls == 1) {
            expect(
              request.headers[HttpHeadersConst.authorization],
              '${HttpHeadersConst.bearer} expired-token',
            );
            return http.Response('', 401);
          }
          expect(
            request.headers[HttpHeadersConst.authorization],
            '${HttpHeadersConst.bearer} renewed-token',
          );
          return http.Response('ok', 200);
        }

        expect(request.url.path, '/api/accounts/refresh');
        expect(jsonDecode(request.body), {
          'refresh_token': 'refresh-token',
          'grant_type': 'refresh_token',
          'client_id': 'mobile-app',
        });
        return http.Response(
          jsonEncode({
            'data': {
              'accessToken': 'renewed-token',
              'refreshToken': 'renewed-refresh-token',
              'tenantId': 'tenant-1',
            },
          }),
          200,
        );
      });
      final api = IHttpImpl<ProjectToken>(
        apiConfig: ApiConfig<ProjectToken>(
          apiUrl: Uri(scheme: 'https', host: 'api.example.test'),
          refreshTokenPath: '/api/accounts/refresh',
          appCache: cache,
          refreshBodyBuilder: (refreshToken) => {
            'refresh_token': refreshToken,
            'grant_type': 'refresh_token',
            'client_id': 'mobile-app',
          },
          refreshTokenFromJson: ProjectToken.fromJson,
        ),
        httpClient: client,
      );

      final response = await api.get('/api/me');

      expect(response.statusCode, 200);
      expect(response.body, 'ok');
      expect(protectedCalls, 2);
      expect(await cache.read(CoreCacheKey.accessToken), 'renewed-token');
      expect(
        await cache.read(CoreCacheKey.refreshToken),
        'renewed-refresh-token',
      );
    });
  });

  group('IGraphQlImpl', () {
    test('decodes paginated query lists without live network calls', () async {
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/graphql');
        return http.Response(
          jsonEncode({
            'data': {
              'shippers': {
                'pageInfo': {'hasNextPage': false},
                'items': [
                  {
                    'fullName': 'Test User',
                    'tinOrNationalID': '123456789',
                    'phoneNumber': '1234567890',
                    'email': 'shipper@example.test',
                    'company_licence': 'ABC123',
                    'location': 'Test Location',
                    'regionServed': 'Test Region',
                  },
                ],
              },
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final api = IGraphQlImpl(
        apiConfig: _config(path: '/graphql'),
        httpClient: client,
      );

      final response = await api.queryList<ShipperRegister, GeneralError>(
        field: 'shippers',
        dataFromJson: ShipperRegister.fromJson,
        errorFromJson: GeneralError.fromJson,
        path: '''
query getShippers {
  shippers {
    pageInfo { hasNextPage }
    items { fullName email }
  }
}
''',
      );

      expect(response, isA<Success<List<ShipperRegister>, GeneralError>>());
      final success = response as Success<List<ShipperRegister>, GeneralError>;
      expect(success.value, hasLength(1));
      expect(success.value.first.email, 'shipper@example.test');
    });

    test(
      'sends Authorization header when token is supplied via InMemoryCacheRepo',
      () async {
        final client = MockClient((request) async {
          expect(
            request.headers[HttpHeadersConst.authorization],
            '${HttpHeadersConst.bearer} gql-token',
          );
          return http.Response(
            jsonEncode({
              'data': {
                'shippers': {
                  'pageInfo': {'hasNextPage': false},
                  'items': [],
                },
              },
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        });
        final api = IGraphQlImpl(
          apiConfig: _config(
            path: '/graphql',
            appCache: _tokenCache('gql-token'),
          ),
          httpClient: client,
        );

        final response = await api.queryList<ShipperRegister, GeneralError>(
          field: 'shippers',
          dataFromJson: ShipperRegister.fromJson,
          errorFromJson: GeneralError.fromJson,
          path:
              'query { shippers { pageInfo { hasNextPage } items { email } } }',
        );

        expect(response, isA<Success<List<ShipperRegister>, GeneralError>>());
      },
    );

    test('sends configured custom headers', () async {
      final client = MockClient((request) async {
        for (final entry in _hibetaHeaders.entries) {
          expect(request.headers[entry.key], entry.value);
        }
        return http.Response(
          jsonEncode({
            'data': {
              'shippers': {
                'pageInfo': {'hasNextPage': false},
                'items': [],
              },
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final api = IGraphQlImpl(
        apiConfig: _config(path: '/graphql', headers: _hibetaHeaders),
        httpClient: client,
      );

      final response = await api.queryList<ShipperRegister, GeneralError>(
        field: 'shippers',
        dataFromJson: ShipperRegister.fromJson,
        errorFromJson: GeneralError.fromJson,
        path: 'query { shippers { pageInfo { hasNextPage } items { email } } }',
      );

      expect(response, isA<Success<List<ShipperRegister>, GeneralError>>());
    });

    test('queryCursorPage parses nodes and pageInfo cursor metadata', () async {
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/graphql');
        return http.Response(
          jsonEncode({
            'data': {
              'shippers': {
                'pageInfo': {'hasNextPage': true, 'endCursor': 'cursor-2'},
                'nodes': [
                  {'fullName': 'Node User', 'email': 'node@example.test'},
                ],
              },
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final api = IGraphQlImpl(
        apiConfig: _config(
          path: '/graphql',
          pageFieldKeys: const PageFieldKeys(itemsKey: 'nodes'),
        ),
        httpClient: client,
      );

      final response = await api.queryCursorPage<ShipperRegister, GeneralError>(
        field: 'shippers',
        dataFromJson: ShipperRegister.fromJson,
        errorFromJson: GeneralError.fromJson,
        path: '''
query getShippers {
  shippers {
    pageInfo { hasNextPage endCursor }
    nodes { fullName email }
  }
}
''',
      );

      expect(
        response,
        isA<Success<CursorPage<ShipperRegister>, GeneralError>>(),
      );
      final success =
          response as Success<CursorPage<ShipperRegister>, GeneralError>;
      expect(success.value.items, hasLength(1));
      expect(success.value.items.first.email, 'node@example.test');
      expect(success.value.hasNextPage, isTrue);
      expect(success.value.endCursor, 'cursor-2');
    });

    test('queryCursorPage supports custom PageFieldKeys', () async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'data': {
              'shipperConnection': {
                'meta': {'more': true, 'cursor': 'custom-cursor'},
                'edges': [
                  {'fullName': 'Custom User', 'email': 'custom@example.test'},
                ],
              },
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final api = IGraphQlImpl(
        apiConfig: _config(
          path: '/graphql',
          pageFieldKeys: const PageFieldKeys(
            itemsKey: 'edges',
            pageInfoKey: 'meta',
            hasNextPageKey: 'more',
            endCursorKey: 'cursor',
          ),
        ),
        httpClient: client,
      );

      final response = await api.queryCursorPage<ShipperRegister, GeneralError>(
        field: 'shipperConnection',
        dataFromJson: ShipperRegister.fromJson,
        errorFromJson: GeneralError.fromJson,
        path: 'query { shipperConnection { meta { more cursor } } }',
      );

      final success =
          response as Success<CursorPage<ShipperRegister>, GeneralError>;
      expect(success.value.items.single.email, 'custom@example.test');
      expect(success.value.hasNextPage, isTrue);
      expect(success.value.endCursor, 'custom-cursor');
    });

    test(
      'queryCursorPage returns empty defaults for missing or malformed page',
      () async {
        var calls = 0;
        final client = MockClient((request) async {
          calls += 1;
          final responseData = calls == 1
              ? {
                  'data': {'otherField': const {}},
                }
              : {
                  'data': {'shippers': 'not-a-page'},
                };
          return http.Response(
            jsonEncode(responseData),
            200,
            headers: {'content-type': 'application/json'},
          );
        });
        final api = IGraphQlImpl(
          apiConfig: _config(path: '/graphql'),
          httpClient: client,
        );

        final missing = await api
            .queryCursorPage<ShipperRegister, GeneralError>(
              field: 'shippers',
              dataFromJson: ShipperRegister.fromJson,
              errorFromJson: GeneralError.fromJson,
              path: 'query { shippers { pageInfo { hasNextPage } } }',
            );
        final malformed = await api
            .queryCursorPage<ShipperRegister, GeneralError>(
              field: 'shippers',
              dataFromJson: ShipperRegister.fromJson,
              errorFromJson: GeneralError.fromJson,
              path: 'query { shippers { pageInfo { hasNextPage } } }',
            );

        for (final response in [missing, malformed]) {
          final success =
              response as Success<CursorPage<ShipperRegister>, GeneralError>;
          expect(success.value.items, isEmpty);
          expect(success.value.hasNextPage, isFalse);
          expect(success.value.endCursor, isNull);
        }
      },
    );

    test('queryCursorPage returns Failure for GraphQL exceptions', () async {
      final client = MockClient((request) async {
        return http.Response(
          jsonEncode({
            'errors': [
              {
                'message': 'GraphQL failed',
                'extensions': {'code': 'BAD_USER_INPUT'},
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final api = IGraphQlImpl(
        apiConfig: _config(path: '/graphql'),
        httpClient: client,
      );

      final response = await api.queryCursorPage<ShipperRegister, GeneralError>(
        field: 'shippers',
        dataFromJson: ShipperRegister.fromJson,
        errorFromJson: GeneralError.fromJson,
        path: 'query { shippers { pageInfo { hasNextPage } } }',
      );

      expect(
        response,
        isA<Failure<CursorPage<ShipperRegister>, GeneralError>>(),
      );
      final failure =
          response as Failure<CursorPage<ShipperRegister>, GeneralError>;
      expect(failure.exception.reasonPhrase, 'GraphQL failed');
    });
  });
}
