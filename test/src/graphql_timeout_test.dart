import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:graphql/client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile_api/mobile_api.dart';

void main() {
  for (final reader in _readers.entries) {
    testWidgets('${reader.key} accepts a response after five seconds', (
      tester,
    ) async {
      final response = Completer<http.Response>();
      final transport = MockClient((_) => response.future);
      addTearDown(transport.close);
      Object? result;
      unawaited(
        reader.value(_graph(transport)).then((value) => result = value),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));
      expect(result, isNull);
      response.complete(_success());
      await tester.pump();
      expect(_successful(result), isTrue);
    });
  }

  for (final method in ['simpleQuery', 'queryDetail']) {
    testWidgets('$method stops a stalled default request after 60 seconds', (
      tester,
    ) async {
      final response = Completer<http.Response>();
      final transport = MockClient((_) => response.future);
      addTearDown(transport.close);
      Object? result;
      unawaited(
        _readers[method]!(_graph(transport)).then((value) => result = value),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 59));
      expect(result, isNull);
      await tester.pump(const Duration(seconds: 1, milliseconds: 1));
      expect(_timedOut(result), isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  for (final deadline in [DurationEnum.shortest, DurationEnum.short]) {
    testWidgets(
      'detail honors a ${deadline.duration.inSeconds}-second override',
      (tester) async {
        final response = Completer<http.Response>();
        final transport = MockClient((_) => response.future);
        addTearDown(transport.close);
        Result<int, DefaultErrorResponse>? result;
        unawaited(
          _detail(
            _graph(transport),
            timeout: deadline,
          ).then((value) => result = value),
        );
        await tester.pump();
        await tester.pump(deadline.duration - const Duration(milliseconds: 1));
        expect(result, isNull);
        await tester.pump(const Duration(milliseconds: 2));
        expect(_timedOut(result), isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'an explicit 30-second request accepts a response after five seconds',
    (tester) async {
      final response = Completer<http.Response>();
      final transport = MockClient((_) => response.future);
      addTearDown(transport.close);
      Result<int, DefaultErrorResponse>? result;
      unawaited(
        _detail(
          _graph(transport),
          timeout: DurationEnum.short,
        ).then((value) => result = value),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));
      expect(result, isNull);
      response.complete(_success());
      await tester.pump();
      expect(result, isA<Success<int, DefaultErrorResponse>>());
      expect((result as Success<int, DefaultErrorResponse>).value, 1);
    },
  );

  test(
    'deadline handling preserves authentication, configured headers and variables',
    () async {
      final transport = MockClient((request) async {
        expect(request.url, Uri.parse('https://api.example.test/graphql'));
        expect(
          request.headers['Authorization'],
          'Bearer synthetic-access-token',
        );
        expect(request.headers['x-client'], 'synthetic-client');
        expect(
          (jsonDecode(request.body) as Map<String, dynamic>)['variables'],
          {'value': 123},
        );
        return _success();
      });
      addTearDown(transport.close);
      final graph = _graph(
        transport,
        cache: InMemoryCacheRepo({
          CoreCacheKey.accessToken: 'synthetic-access-token',
        }),
        headers: {'x-client': 'synthetic-client'},
      );
      expect(
        await _detail(graph, timeout: DurationEnum.short),
        isA<Success<int, DefaultErrorResponse>>(),
      );
    },
  );
}

typedef _Reader = Future<Object?> Function(IGraphQl graph);

final _readers = <String, _Reader>{
  'simpleQuery': (graph) => graph.simpleQuery(path: _query),
  'queryDetail': (graph) => graph.queryDetail<int, DefaultErrorResponse>(
    path: _query,
    field: 'syntheticValue',
    dataFromJson: _decode,
    errorFromJson: DefaultErrorResponse.fromJson,
  ),
  'queryMultiple': (graph) => graph.queryMultiple<int, DefaultErrorResponse>(
    path: _query,
    dataFromJson: (json) =>
        _decode(json['syntheticValue'] as Map<String, dynamic>),
    errorFromJson: DefaultErrorResponse.fromJson,
  ),
  'detail': _detail,
  'queryList': (graph) => graph.queryList<int, DefaultErrorResponse>(
    path: _query,
    field: 'syntheticValue',
    dataFromJson: _decode,
    errorFromJson: DefaultErrorResponse.fromJson,
  ),
  'queryCursorPage': (graph) =>
      graph.queryCursorPage<int, DefaultErrorResponse>(
        path: _query,
        field: 'syntheticValue',
        dataFromJson: _decode,
        errorFromJson: DefaultErrorResponse.fromJson,
      ),
  'list': (graph) => graph.list<int, DefaultErrorResponse>(
    path: _query,
    field: 'syntheticValue',
    dataFromJson: _decode,
    errorFromJson: DefaultErrorResponse.fromJson,
  ),
};

IGraphQl _graph(
  http.Client transport, {
  ICacheRepo? cache,
  Map<String, String> headers = const {},
}) => IGraphQlImpl<IBOAuth2Token>(
  apiConfig: ApiConfig<IBOAuth2Token>(
    apiUrl: Uri.parse('https://api.example.test/graphql'),
    refreshTokenPath: '/unused',
    appCache: cache,
    headers: headers,
  ),
  httpClient: transport,
);

Future<Result<int, DefaultErrorResponse>> _detail(
  IGraphQl graph, {
  DurationEnum? timeout,
}) => graph.detail<int, DefaultErrorResponse>(
  path: _query,
  field: 'syntheticValue',
  params: {'value': 123},
  dataFromJson: _decode,
  errorFromJson: DefaultErrorResponse.fromJson,
  timeout: timeout,
);

int _decode(Map<String, dynamic> json) => json['value'] as int;

bool _successful(Object? result) => result is QueryResult<Object?>
    ? !result.hasException
    : result is Success<Object?, DefaultErrorResponse>;

bool _timedOut(Object? result) {
  if (result case Failure<Object?, DefaultErrorResponse>(:final exception)) {
    return exception.reasonPhrase?.contains('TimeoutException') == true;
  }
  if (result case QueryResult<Object?>(:final exception)) {
    final error = exception?.linkException;
    return error is UnknownException &&
        error.originalException is TimeoutException;
  }
  return false;
}

http.Response _success() => http.Response(
  jsonEncode({
    'data': {
      'syntheticValue': {
        'value': 1,
        'items': [
          {'value': 1},
        ],
        'pageInfo': {'hasNextPage': false, 'endCursor': null},
      },
    },
  }),
  200,
  headers: {'content-type': 'application/json'},
);

const _query =
    r'query SyntheticRead($value: Int) { syntheticValue(value: $value) { value items { value } pageInfo { hasNextPage endCursor } } }';
